# `mxlang::Machine`: v1 target activation loop (scaffolding).
#
# This is the first slice of the VISION §2.1 target kernel, placed beside the
# legacy `mxlang::Machine`. It runs a `Unit` through the tag direction:
#
#   exec(ctx, act, node)     -> Directive   statement entry (leaf or STAY)
#   enter(ctx, act, node)    -> Directive   activation start (after STAY)
#   resume(ctx, act, node)   -> Directive   child/effect continuation
#   unwind(ctx, act, node, kind) -> Directive  non-local exit (PASS falls through)
#
# v1 rule (documented, not yet final):
#   * every reached node starts with `exec`;
#   * `exec -> STAY` means "open an activation"; the kernel pushes it, then calls
#     `enter` to start it (spike D's `enter` model);
#   * `exec -> DONE/HALT/RAISE` is an inline leaf: no activation is pushed;
#   * `PUSH(child)` runs the child via `exec`; a leaf that completes inline is not
#     kept on the stack (VISION §2.1.3 leaf rule);
#   * `STAY` from `enter`/`resume` asks the kernel to resume that activation;
#   * `unwind` is the only non-local exit; `PASS` pops and keeps unwinding.
#
# Provider tag sets (`StdStatements`, `StdExpressions`, `Workflow`, `XRule`,
# and extension providers) register through `Registry`; this file knows no tag
# names.

from mxtree import XMLform

from .activation import Activation
from .capability import standard_capabilities
from .code_view import CodeHandle, CodeView
from .common import (
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
    x_count,
    x_tag,
    x_text,
)
from .directive import (
    DIRECTIVE_DONE,
    DIRECTIVE_HALT,
    DIRECTIVE_PASS,
    DIRECTIVE_PUSH,
    DIRECTIVE_RAISE,
    DIRECTIVE_STAY,
    DIRECTIVE_YIELD,
    Directive,
)
from .effect import Effect
from .limits import MachineLimits
from .effect_result import EffectResult
from .fault import Fault
from .numbers import Value
from .paths import (
    PathStep,
    get_path_steps,
    graft_path,
    replace_path_contents_steps,
    replace_root_contents,
    split_root,
)
from .registry import FrozenRegistry, Registry, verify_fingerprints
from .std_statements import StdStatements
from .tag_ctx import EvalChildFn, TagCtx
from .target_exprs import StdExpressions
from .program import Program
from .unit import Symbol
from .unwind import UNWIND_FAULT, UNWIND_RETURN, UnwindStack, UnwindState


# ---- kernel-provided TagCtx callbacks (no hidden state) --------------------

def target_read_path(mut ctx: TagCtx, path: String) raises -> Optional[XMLform]:
    var parts = split_root(path)
    var root = parts[0]
    var rest = parts[1]
    if root == "$in":
        if rest.byte_length() == 0:
            return Optional[XMLform](ctx.input.copy())
        return get_path_steps(
            ctx.input, ctx.cached_steps(rest)
        )
    if root == "$msg":
        if rest.byte_length() == 0:
            return Optional[XMLform](ctx.message.copy())
        return get_path_steps(
            ctx.message, ctx.cached_steps(rest)
        )
    if root == "$out":
        if rest.byte_length() == 0:
            return Optional[XMLform](ctx.out_doc.copy())
        return get_path_steps(
            ctx.out_doc, ctx.cached_steps(rest)
        )
    return get_path_steps(ctx.data, ctx.cached_steps(rest))


def _write_doc(
    mut doc: XMLform, steps: List[PathStep], path: String, rest: String, tree: XMLform
) raises:
    if x_count(tree) == 0 and len(tree.attributeNames()) == 0:
        var box = XMLform("v")
        _ = box.setText(x_text(tree))
        replace_path_contents_steps(doc, steps, path, box)
    elif rest.byte_length() == 0:
        replace_root_contents(doc, tree)
    else:
        graft_path(doc, rest, tree)


def target_write_path(mut ctx: TagCtx, path: String, tree: XMLform) raises:
    var parts = split_root(path)
    var root = parts[0]
    var rest = parts[1]
    if root == "$in" or root == "$msg":
        raise Error("static: root is read-only")
    if root == "$out":
        _write_doc(ctx.out_doc, ctx.cached_steps(rest), rest, rest, tree)
        return
    _write_doc(ctx.data, ctx.cached_steps(rest), rest, rest, tree)


# ---- standard target ops for this slice ------------------------------------

def target_authoring_registry() raises -> Registry:
    var reg = Registry()
    reg.register_capabilities(standard_capabilities())
    _ = reg.register_effect("invoke")
    StdStatements.register(reg)
    StdExpressions.register(reg)
    return reg^


def _word_len(b: Span[UInt8, _], start: Int) -> Int:
    var i = start
    while i < len(b):
        var c = b[i]
        if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95:
            i += 1
        else:
            break
    return i - start


def split_fault_parts(message: String) -> Tuple[String, String, String]:
    var b = message.as_bytes()
    var n = _word_len(b, 0)
    if n == 0 or n + 1 >= len(b) or b[n] != 58 or b[n + 1] != 32:
        return (String("fault"), String(), message.copy())
    var code = String(message[byte=0:n])
    var rest = n + 2
    var m = _word_len(b, rest)
    if m > 0 and rest + m + 1 < len(b) and b[rest + m] == 58 and b[rest + m + 1] == 32:
        return (
            code,
            String(message[byte=rest : rest + m]),
            String(message[byte=rest + m + 2 :]),
        )
    return (code, String(), String(message[byte=rest:]))


# ---- kernel ----------------------------------------------------------------

def _code_view_from_program(var program: Program) -> CodeView:
    var symbols = List[Symbol]()
    for i in range(len(program.symbols)):
        symbols.append(program.symbols[i].symbol())
    var eval_ops = List[EvalChildFn]()
    for i in range(len(program.frozen.op_entries)):
        eval_ops.append(program.frozen.op_entries[i].eval)
    return CodeView(
        program.units.copy(),
        symbols^,
        program.frozen,
        program.entry_unit,
        program.entry_node,
        program.generation,
        eval_ops^,
    )


def _install_program(var program: Program) raises -> CodeHandle:
    verify_fingerprints(program.frozen)
    if program.content_hash != program._compute_content_hash():
        raise Error("static: program content hash mismatch")
    return CodeHandle(_code_view_from_program(program^))


struct Machine(Movable):
    var code: CodeHandle
    var generation: Int
    var unit_index: Int
    var ctx: TagCtx
    var stack: List[Activation]
    var unwinds: UnwindStack
    var directive_unit: Int
    var status: Int
    var steps: Int
    var limits: MachineLimits
    var pending: Directive
    var pending_effect: Optional[Effect]
    var fault: Fault
    var started: Bool

    def __init__(
        out self,
        var tree: XMLform,
        var data: XMLform,
        frozen: FrozenRegistry,
        limits: MachineLimits = MachineLimits(),
    ) raises:
        var sources = List[XMLform]()
        sources.append(tree^)
        self = Machine(Program(sources^, frozen), data^, limits)

    def __init__(
        out self,
        var program: Program,
        var data: XMLform,
        limits: MachineLimits = MachineLimits(),
    ) raises:
        self = Machine(_install_program(program^), data^, limits)

    def __init__(
        out self,
        code: CodeHandle,
        var data: XMLform,
        limits: MachineLimits = MachineLimits(),
    ) raises:
        self.code = code.copy()
        self.generation = code.ptr[].generation
        self.unit_index = -1
        self.directive_unit = self.code.ptr[].entry_unit
        self.ctx = TagCtx(
            data^,
            read_path=target_read_path,
            write_path=target_write_path,
            steps=0,
            fuel=limits.fuel,
            max_output_bytes=limits.max_output_bytes,
        )
        self.stack = List[Activation]()
        self.unwinds = UnwindStack()
        self.status = STATUS_RUNNING
        self.steps = 0
        self.limits = limits
        self.pending = Directive(DIRECTIVE_DONE)
        self.pending_effect = Optional[Effect]()
        self.fault = Fault()
        self.started = False
        self._apply_code()

    def restart(mut self) raises:
        # Delivery boundary: drop the previous run's scope, result, output, and
        # fault but keep the machine's data document.
        self.reset()

    def reset(mut self) raises:
        var data = self.ctx.data.copy()
        self.unit_index = -1
        self.directive_unit = self.code.ptr[].entry_unit
        self.ctx = TagCtx(
            data^,
            read_path=target_read_path,
            write_path=target_write_path,
            steps=0,
            fuel=self.limits.fuel,
            max_output_bytes=self.limits.max_output_bytes,
        )
        self.stack = List[Activation]()
        self.unwinds = UnwindStack()
        self.status = STATUS_RUNNING
        self.steps = 0
        self.pending = Directive(DIRECTIVE_DONE)
        self.pending_effect = Optional[Effect]()
        self.fault = Fault()
        self.started = False
        self._apply_code()

    def _apply_code(mut self):
        var entry = self.code.ptr[].entry_unit
        var unit = self.code.ptr[].units[entry].copy()
        var eval_ops = self.code.ptr[].eval_ops.copy()
        var symbols = self.code.ptr[].symbols.copy()
        var natives = self.code.ptr[].frozen.native_table.copy()
        var allowed_caps = self.code.ptr[].frozen.allowed_caps.copy()
        var effect_names = self.code.ptr[].frozen.effect_table.copy()
        self.ctx.set_code(
            unit^, eval_ops^, symbols, natives^, allowed_caps, effect_names
        )
        self.unit_index = entry

    def _ensure_unit(mut self, unit_idx: Int) raises:
        if self.unit_index == unit_idx:
            return
        self.unit_index = unit_idx
        self.ctx.set_unit(self.code.ptr[].units[unit_idx].copy())

    def code_handle(self) -> CodeHandle:
        return self.code.copy()

    def entry(self) -> Tuple[Int, Int]:
        return self.code.entry()

    def data(self) raises -> XMLform:
        return self.ctx.data.copy()

    def replace_data(mut self, data: XMLform) raises:
        self.ctx.data = data.clone()

    def result_doc(self) -> XMLform:
        return self.ctx.out_doc.copy()

    def set_scope(mut self, input: XMLform, message: XMLform) raises:
        # The host scope of one delivery: `$in` and `$msg` are replaced and the
        # effect sequence restarts. Call at a delivery boundary, not mid-run.
        self.ctx.input = input.clone()
        self.ctx.message = message.clone()
        self.ctx.effect_seq = 0

    def fault_code(self) -> String:
        return self.fault.code.copy()

    def output_text(self) -> String:
        return self.ctx.output_text()

    def has_result(self) -> Bool:
        return self.ctx.has_return or self.ctx.has_return_tree

    def has_result_tree(self) -> Bool:
        return self.ctx.has_return_tree

    def result(self) raises -> Value:
        return self.ctx.returned_value()

    def result_tree(self) raises -> XMLform:
        return self.ctx.returned_tree()

    def call_result(self) raises -> Value:
        return self.ctx.call_result()

    def call_result_tree(self) raises -> XMLform:
        return self.ctx.call_tree_value()

    def eval(mut self, node: XMLform) raises -> Value:
        return self.ctx.eval(node)

    def eval_bool(mut self, node: XMLform) raises -> Bool:
        return self.ctx.eval_bool(node)

    def eval_int(mut self, node: XMLform) raises -> Int:
        return self.ctx.eval_int(node)

    def _op_at(self, unit_idx: Int, node_id: Int) raises -> Int:
        if node_id < 0 or node_id >= len(self.code.ptr[].units[unit_idx].binding):
            raise Error("state: bad node id " + String(node_id))
        var op = self.code.ptr[].units[unit_idx].binding[node_id]
        if op < 0:
            raise Error(
                "static: unknown tag <"
                + x_tag(self.code.ptr[].units[unit_idx].tree.nodeById(node_id))
                + ">"
            )
        if op >= len(self.code.ptr[].frozen.op_table):
            raise Error("state: bad op id " + String(op))
        return op

    def _push_activation(mut self, var act: Activation) raises:
        if len(self.stack) >= self.limits.max_call_depth:
            raise Error("depth: call depth exceeded")
        self.stack.append(act^)

    def _start(mut self, unit_idx: Int, node_id: Int) raises -> Directive:
        var op = self._op_at(unit_idx, node_id)
        var act = Activation(op, node_id, scope=self.ctx.scope, unit=unit_idx)
        var node = self.code.ptr[].units[unit_idx].tree.nodeById(node_id)
        self.directive_unit = unit_idx
        self._ensure_unit(unit_idx)
        var d = self.code.ptr[].frozen.op_entries[op].exec(self.ctx, act, node)
        if d.code == DIRECTIVE_STAY:
            d = self.code.ptr[].frozen.op_entries[op].enter(self.ctx, act, node)
            if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY or d.code == DIRECTIVE_YIELD:
                self._push_activation(act^)
            return d^
        if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_YIELD:
            self._push_activation(act^)
        return d^

    def _resume_top(mut self) raises -> Directive:
        var top = len(self.stack) - 1
        var act = self.stack[top].copy()
        var op = self._op_at(act.unit, act.node)
        var node = self.code.ptr[].units[act.unit].tree.nodeById(act.node)
        self.directive_unit = act.unit
        self._ensure_unit(act.unit)
        self.ctx.scope = act.scope
        var d = self.code.ptr[].frozen.op_entries[op].resume(self.ctx, act, node)
        if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY or d.code == DIRECTIVE_YIELD:
            self.stack[top] = act^
        return d^

    def _unwind_top(mut self, kind: Int) raises -> Directive:
        var top = len(self.stack) - 1
        var act = self.stack[top].copy()
        var op = self._op_at(act.unit, act.node)
        var node = self.code.ptr[].units[act.unit].tree.nodeById(act.node)
        self.directive_unit = act.unit
        self._ensure_unit(act.unit)
        self.ctx.scope = act.scope
        var d = self.code.ptr[].frozen.op_entries[op].unwind(self.ctx, act, node, kind)
        if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY:
            self.stack[top] = act^
        return d^

    def _unwind(mut self, kind: Int) raises -> Directive:
        self.unwinds.push(UnwindState(kind, self.fault.copy()))
        while len(self.stack) > 0:
            var d = self._unwind_top(kind)
            if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY:
                _ = self.unwinds.pop()
                return d^
            if d.code == DIRECTIVE_DONE:
                _ = self.stack.pop()
                _ = self.unwinds.pop()
                if len(self.stack) == 0:
                    self.status = STATUS_DONE
                    return Directive(DIRECTIVE_DONE)
                return self._resume_top()
            _ = self.stack.pop()
            self.unwinds.refresh(kind, self.fault)
        var state = self.unwinds.pop()
        if state.kind == UNWIND_RETURN:
            self._mirror_return()
            self.status = STATUS_DONE
            return Directive(DIRECTIVE_DONE)
        if state.kind != UNWIND_FAULT or state.fault.code.byte_length() == 0:
            self.fault.code = "unwind"
            self.fault.message = "uncaught unwind kind " + String(state.kind)
            self.fault.step = self.steps
        self.status = STATUS_FAULTED
        return Directive(DIRECTIVE_DONE)

    def _mirror_return(mut self) raises:
        # A top-level RETURN commits into the writable `$out` result document,
        # matching the bundled engine; a CALL consumes its own RETURN first.
        if self.ctx.has_return_tree:
            replace_root_contents(self.ctx.out_doc, self.ctx.returned_tree())
        elif self.ctx.has_return:
            _ = self.ctx.out_doc.setText(self.ctx.returned_value().canonical())

    def _set_error(mut self, message: String):
        var parts = split_fault_parts(message)
        self.fault.code = parts[0]
        self.fault.subcode = parts[1]
        self.fault.message = parts[2]
        self.fault.step = self.steps
        self.ctx.fault_code = parts[0]
        self.ctx.fault_subcode = parts[1]

    def _fail(mut self, code: String, message: String):
        self.fault.code = code.copy()
        self.fault.message = message.copy()
        self.fault.step = self.steps
        self.status = STATUS_FAULTED

    def _budget(mut self):
        self.fault.code = "budget"
        self.fault.message = "fuel exhausted"
        self.fault.step = self.steps
        self.status = STATUS_SUSPENDED

    def run(mut self) raises:
        if self.status != STATUS_RUNNING:
            return
        self._run_body()

    def run_slice(mut self, fuel: Int) raises:
        # A host slice gets a fresh budget, exactly like the bundled engine's
        # `run(max_steps)`: the budget is measured from the current step count
        # and a suspended machine resumes.
        self.limits.fuel = self.steps + fuel
        if self.status == STATUS_SUSPENDED:
            self.status = STATUS_RUNNING
            self.fault = Fault()
        self.run()

    def _run_body(mut self) raises:
        var d: Directive
        if not self.started:
            self.started = True
            try:
                d = self._start(self.code.ptr[].entry_unit, self.code.ptr[].entry_node)
            except e:
                self._set_error(String(e))
                d = self._unwind(UNWIND_FAULT)
                if self.status != STATUS_RUNNING:
                    return
            if d.code == DIRECTIVE_DONE and len(self.stack) == 0:
                self.status = STATUS_DONE
                return
        else:
            d = self.pending.copy()
        while True:
            # Keep the in-flight directive so a suspended machine resumes it
            # exactly once instead of replaying a stale one.
            self.pending = d.copy()
            self.steps += 1
            if self.steps > self.limits.fuel:
                self._budget()
                return
            self.ctx.steps = self.steps
            self.ctx.fuel = self.limits.fuel - self.steps
            try:
                if d.code == DIRECTIVE_DONE:
                    if len(self.stack) == 0:
                        self.status = STATUS_DONE
                        return
                    _ = self.stack.pop()
                    if len(self.stack) == 0:
                        self.status = STATUS_DONE
                        return
                    d = self._resume_top()
                elif d.code == DIRECTIVE_PUSH:
                    var push_unit = self.directive_unit
                    if self.ctx.call_unit >= 0:
                        push_unit = self.ctx.take_call_unit()
                    var child = self._start(push_unit, d.arg)
                    if child.code == DIRECTIVE_DONE:
                        if len(self.stack) == 0:
                            self.status = STATUS_DONE
                            return
                        d = self._resume_top()
                    else:
                        d = child^
                elif d.code == DIRECTIVE_STAY:
                    d = self._resume_top()
                elif d.code == DIRECTIVE_HALT:
                    self.status = STATUS_DONE
                    return
                elif d.code == DIRECTIVE_RAISE:
                    d = self._unwind(d.arg)
                    if self.status != STATUS_RUNNING:
                        return
                elif d.code == DIRECTIVE_YIELD:
                    try:
                        self.pending_effect = Optional[Effect](self.ctx.take_effect())
                    except e:
                        self._fail("state", String(e))
                        return
                    self.pending = Directive(DIRECTIVE_STAY)
                    self.status = STATUS_EFFECT
                    return
                elif d.code == DIRECTIVE_PASS:
                    self._fail("state", "PASS outside unwind")
                    return
                else:
                    self._fail("state", "bad directive code " + String(d.code))
                    return
            except e:
                self._set_error(String(e))
                d = self._unwind(UNWIND_FAULT)
                if self.status != STATUS_RUNNING:
                    return
                continue

    def resume_fault(mut self, code: String, message: String) raises:
        if self.status != STATUS_EFFECT:
            raise Error("state: resume_fault without a pending effect")
        self.pending_effect = Optional[Effect]()
        self.status = STATUS_RUNNING
        self._set_error(code + ": " + message)
        self.pending = self._unwind(UNWIND_FAULT)
        self.run()

    def resume_effect(mut self, result: EffectResult) raises:
        if self.status != STATUS_EFFECT:
            raise Error("state: resume_effect without a pending effect")
        self.ctx.set_result(result)
        self.pending_effect = Optional[Effect]()
        self.status = STATUS_RUNNING
        self.pending = Directive(DIRECTIVE_STAY)
        self.run()


def target_registry() raises -> FrozenRegistry:
    var reg = target_authoring_registry()
    return reg.freeze()
