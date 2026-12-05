from std.memory import ArcPointer

from mxtree import XMLform
from .builtins import builtin_registry, validate_path_attr_for_effect
from .common import *
from .directive import DIRECTIVE_DONE, DIRECTIVE_HALT, DIRECTIVE_RAISE, DIRECTIVE_STAY, DIRECTIVE_YIELD, Directive
from .edit import FramePatch, collect_nodes, plan_frame_patches
from .effect_result import EffectResult
from .fault import Fault, is_catchable, make_fault, status_allows
from .frames import (
    CTL_BREAK,
    CTL_CONTINUE,
    CTL_GRAPH_FINISH,
    CTL_GOTO,
    CTL_HALT,
    CTL_LOOP_AGAIN,
    CTL_LOOP_EXIT,
    CTL_NONE,
    CTL_POP,
    CTL_PUSH_BLOCK,
    CTL_PUSH_CALL,
    CTL_PUSH_LOOP,
    CTL_PUSH_TRY,
    CTL_RETURN,
    CTL_SUSPEND,
    Frame,
    control_kind,
    frame_rule,
)
from .numbers import *
from .unwind import UNWIND_FAULT
from .paths import (
    child_by_tag,
    first_child_id,
    get_path,
    graft_path,
    replace_root_contents,
    parse_path,
    replace_path_contents,
    set_path,
    split_root,
)
from .program import Program
from .registry import (
    Effect,
    MachineCtx,
    Registry,
    Control,
    copy_effect,
    copy_fault,
    make_effect_id,
)


def node_for(m: Machine, doc: Int, id: Int) raises -> XMLform:
    if id == NONE:
        raise Error("state: missing frame node")
    if doc == DOC_PROGRAM:
        return m.program_ref[].program.tree.nodeById(id)
    if doc == DOC_RULES and m.program_ref[].rules:
        return m.program_ref[].rules.value().tree.nodeById(id)
    raise Error("state: stale frame doc")


def machine_status_directive(status: Int) -> Directive:
    if status == STATUS_DONE:
        return Directive(DIRECTIVE_DONE)
    if status == STATUS_EFFECT:
        return Directive(DIRECTIVE_YIELD)
    if status == STATUS_FAULTED:
        return Directive(DIRECTIVE_RAISE, UNWIND_FAULT)
    if status == STATUS_ABORTED:
        return Directive(DIRECTIVE_HALT)
    return Directive(DIRECTIVE_STAY)


struct Machine(Movable):
    var program_ref: ArcPointer[Program]
    var data: XMLform
    var input: XMLform
    var message: XMLform
    var limits: MachineLimits
    var stack: List[Frame]
    var output: List[String]
    var output_bytes: Int
    var result: XMLform
    var result_written: Bool
    var steps: Int
    var expr_steps: Int
    var fuel: Int
    var status: Int
    var pending_effect: Optional[Effect]
    var call_depth: Int
    var scope_id: Int
    var generation: Int
    var effect_seq: Int
    var delivery_id: String
    var eval_doc: Int
    var fault: Fault
    var pending_unwind: Fault
    var unwind_after_finally: Bool

    def __init__(
        out self,
        program: XMLform,
        data: XMLform,
        rules: Optional[XMLform] = None,
        limits: MachineLimits = MachineLimits(),
    ) raises:
        var registry = builtin_registry()
        self.program_ref = ArcPointer(Program(program.copy(), rules, registry^))
        self.data = data.copy()
        self.input = XMLform("in")
        self.message = XMLform("msg")
        self.limits = limits
        self.stack = List[Frame]()
        self.output = List[String]()
        self.output_bytes = 0
        self.result = XMLform("out")
        self.result_written = False
        self.steps = 0
        self.expr_steps = 0
        self.fuel = self.limits.fuel
        self.status = STATUS_RUNNING
        self.pending_effect = Optional[Effect]()
        self.call_depth = 0
        self.scope_id = 0
        self.generation = 0
        self.effect_seq = 0
        self.delivery_id = String()
        self.eval_doc = DOC_PROGRAM
        self.fault = Fault()
        self.pending_unwind = Fault()
        self.unwind_after_finally = False
        self._reset_stack()

    def __init__(
        out self,
        program: XMLform,
        data: XMLform,
        rules: Optional[XMLform],
        limits: MachineLimits,
        var registry: Registry,
    ) raises:
        self.program_ref = ArcPointer(Program(program.copy(), rules, registry^))
        self.data = data.copy()
        self.input = XMLform("in")
        self.message = XMLform("msg")
        self.limits = limits
        self.stack = List[Frame]()
        self.output = List[String]()
        self.output_bytes = 0
        self.result = XMLform("out")
        self.result_written = False
        self.steps = 0
        self.expr_steps = 0
        self.fuel = self.limits.fuel
        self.status = STATUS_RUNNING
        self.pending_effect = Optional[Effect]()
        self.call_depth = 0
        self.scope_id = 0
        self.generation = 0
        self.effect_seq = 0
        self.delivery_id = String()
        self.eval_doc = DOC_PROGRAM
        self.fault = Fault()
        self.pending_unwind = Fault()
        self.unwind_after_finally = False
        self._reset_stack()

    def _reset_stack(mut self) raises:
        self.stack = List[Frame]()
        self.eval_doc = DOC_PROGRAM
        ref compiled = self.program_ref[]
        if compiled.graph_mode:
            self.enter_node(compiled.entry.copy())
        else:
            var tree = compiled.program.tree
            var root_id = tree.nodeId()
            self.stack.append(
                Frame(FR_BLOCK, DOC_PROGRAM, root_id, root_id, first_child_id(tree))
            )

    def restart(mut self) raises:
        self.output = List[String]()
        self.output_bytes = 0
        self.input = XMLform("in")
        self.message = XMLform("msg")
        self.result = XMLform("out")
        self.result_written = False
        self.steps = 0
        self.expr_steps = 0
        self.fuel = self.limits.fuel
        self.pending_effect = Optional[Effect]()
        self.call_depth = 0
        self.scope_id = 0
        self.effect_seq = 0
        self.delivery_id = String()
        self.fault = Fault()
        self.pending_unwind = Fault()
        self.unwind_after_finally = False
        self.move(STATUS_RUNNING)
        self._reset_stack()

    def program_generation(self) -> Int:
        return self.generation

    def enter_node(mut self, name: String) raises:
        ref compiled = self.program_ref[]
        if name not in compiled.nodes:
            fail("state", "unknown node '" + name + "'", Optional[XMLform](), self.steps)
        var node = compiled.nodes[name].copy()
        var fr = Frame(
            FR_GRAPH,
            DOC_PROGRAM,
            node.nodeId(),
            node.nodeId(),
            first_child_id(node),
        )
        fr.node_name = name.copy()
        self.stack.append(fr^)

    def charge(mut self, n: Int) raises:
        if self.fuel < n:
            fail("budget", "fuel exhausted", Optional[XMLform](), self.steps)
        self.fuel -= n

    def set_scope(mut self, input_xml: XMLform, message_xml: XMLform) raises:
        self.input = input_xml.clone()
        self.message = message_xml.clone()
        self.effect_seq = 0
        self.delivery_id = String()
        for child in message_xml.children():
            if x_tag(child) == String("id"):
                self.delivery_id = x_text(child).copy()
                break

    def _read_path(mut self, path: String) raises -> Optional[XMLform]:
        var parts = split_root(path)
        var root = parts[0]
        var rest = parts[1]
        var doc: XMLform
        if root == "$in":
            doc = self.input.copy()
        elif root == "$msg":
            doc = self.message.copy()
        elif root == "$out":
            doc = self.result.copy()
        else:
            doc = self.data.copy()
        if rest.byte_length() == 0:
            return as_optional(doc.copy())
        return get_path(doc, rest)

    def _context(mut self) raises -> MachineCtx:
        ref compiled = self.program_ref[]
        var ctx = MachineCtx(compiled.registry, self.data.copy())
        ctx.input = self.input.copy()
        ctx.message = self.message.copy()
        ctx.result = self.result.copy()
        ctx.result_written = self.result_written
        ctx.output = self.output.copy()
        ctx.output_bytes = self.output_bytes
        ctx.steps = self.steps
        ctx.expr_steps = self.expr_steps
        ctx.fuel = self.fuel
        ctx.status = self.status
        if self.pending_effect:
            ctx.pending_effect = Optional[Effect](copy_effect(self.pending_effect.value()))
        ctx.call_depth = self.call_depth
        ctx.eval_doc = self.eval_doc
        ctx.scope_id = self.scope_id
        ctx.generation = self.generation
        ctx.effect_seq = self.effect_seq
        ctx.fault = copy_fault(self.fault)
        ctx.limits = self.limits
        ctx.rule_defs = compiled.rule_defs.copy()
        return ctx^

    def _sync(mut self, mut ctx: MachineCtx) raises:
        self.data = ctx.data.copy()
        self.input = ctx.input.copy()
        self.message = ctx.message.copy()
        self.result = ctx.result.copy()
        self.result_written = ctx.result_written
        self.output = ctx.output.copy()
        self.output_bytes = ctx.output_bytes
        self.steps = ctx.steps
        self.expr_steps = ctx.expr_steps
        self.fuel = ctx.fuel
        self.status = ctx.status
        if ctx.pending_effect:
            var effect = copy_effect(ctx.pending_effect.value())
            effect.scope = self.scope_id
            effect.generation = self.program_generation()
            self.pending_effect = Optional[Effect](effect^)
        else:
            self.pending_effect = Optional[Effect]()
        self.call_depth = ctx.call_depth
        self.effect_seq = ctx.effect_seq
        self.eval_doc = ctx.eval_doc
        self.fault = copy_fault(ctx.fault)

    def eval(mut self, node: XMLform) raises -> Value:
        var ctx = self._context()
        var value = ctx.eval(node)
        self._sync(ctx)
        return value^

    def eval_bool(mut self, node: XMLform) raises -> Bool:
        return self.eval(node).as_bool()

    def eval_int(mut self, node: XMLform) raises -> Int:
        return self.eval(node).as_int()

    def is_done(self) -> Bool:
        return self.status == STATUS_DONE

    def is_failed(self) -> Bool:
        return self.status == STATUS_FAULTED or self.status == STATUS_ABORTED

    def is_suspended(self) -> Bool:
        return self.status == STATUS_SUSPENDED

    def can_move(self, to: Int) -> Bool:
        return status_allows(self.status, to)

    def move(mut self, to: Int) raises:
        if to == self.status:
            return
        if not self.can_move(to):
            raise Error(
                "state: illegal machine transition "
                + String(self.status)
                + " -> "
                + String(to)
            )
        self.status = to
        if to == STATUS_RUNNING:
            self.fault = Fault()

    def _record_fault(mut self, message: String, node: Optional[XMLform]) raises:
        self.fault = make_fault(message, node, self.steps)
        if self.fault.code == "budget":
            self.move(STATUS_SUSPENDED)
        else:
            self.move(STATUS_FAULTED)

    def output_text(self) -> String:
        var out = String("")
        for line in self.output:
            out += line
        return out^

    def step(mut self) raises -> Directive:
        if (
            self.status == STATUS_EFFECT
            or self.status == STATUS_FAULTED
            or self.status == STATUS_ABORTED
        ):
            fail("state", "step on a suspended or failed machine", Optional[XMLform](), self.steps)
        if self.status == STATUS_SUSPENDED:
            self.move(STATUS_RUNNING)
        if self.status == STATUS_DONE or len(self.stack) == 0:
            self.move(STATUS_DONE)
            return machine_status_directive(self.status)
        var top = len(self.stack) - 1
        var current = Optional[XMLform]()
        var saved_frame = self.stack[top].copy()
        var ctx = self._context()
        try:
            self.charge(1)
            self.steps += 1
            ctx.steps = self.steps
            ctx.fuel = self.fuel
            if self.stack[top].cursor == NONE:
                self._exhaust_frame()
                return machine_status_directive(self.status)
            self.eval_doc = self.stack[top].doc
            ctx.eval_doc = self.eval_doc
            var node = node_for(
                self, self.stack[top].doc, self.stack[top].cursor
            )
            current = as_optional(node)
            self.stack[top].cursor = node.nextElementSiblingId()
            var sig = ctx.dispatch_stmt(node)
            self._sync(ctx)
            self.control(sig)
            if self.status == STATUS_RUNNING and len(self.stack) == 0:
                self.move(STATUS_DONE)
        except e:
            self._sync(ctx)
            self._restore_cursor(saved_frame)
            var message = String(e)
            if not self._handle_fault(message, current):
                self._record_fault(message, current)
        return machine_status_directive(self.status)

    def step_directive(mut self) raises -> Directive:
        return self.step()

    def run(mut self, max_steps: Int = DEFAULT_FUEL) raises:
        self.fuel = max_steps
        if self.status == STATUS_SUSPENDED:
            self.move(STATUS_RUNNING)
        while self.status == STATUS_RUNNING:
            _ = self.step()

    def yield_effect(mut self, request: XMLform, into: String) raises:
        if self.status != STATUS_RUNNING:
            fail("state", "effect yielded from a non-running machine", Optional[XMLform](), self.steps)
        validate_path_attr_for_effect(into)
        var effect_seq = self.effect_seq
        self.effect_seq += 1
        self.pending_effect = Effect(
            request,
            into,
            self.scope_id,
            self.generation,
            make_effect_id(self.scope_id, self.generation, effect_seq, request),
            effect_seq,
        )
        self.move(STATUS_EFFECT)

    def resume(mut self, result: EffectResult) raises:
        if self.status != STATUS_EFFECT or not self.pending_effect:
            fail("state", "resume without a pending effect", Optional[XMLform](), self.steps)
        var into = self.pending_effect.value().into.copy()
        if result.has_parts():
            self._resume_parts(result)
        else:
            self._resume_single(result, into)
        self.pending_effect = Optional[Effect]()
        self.move(STATUS_RUNNING)

    def _resume_single(mut self, result: EffectResult, into: String) raises:
        var text = result.canonical()
        if into.byte_length() == 0:
            if text.byte_length() > self.limits.max_output_bytes:
                fail("limit", "output limit exceeded", Optional[XMLform](), self.steps)
            return
        var splice = split_root(into)
        var root = splice[0]
        var rest = splice[1]
        if root == "$in" or root == "$msg":
            fail("static", "root '" + root + "' is read-only", Optional[XMLform](), self.steps)
        var target: XMLform
        if root == "$out":
            target = self.result.copy()
        else:
            target = self.data.copy()
        var candidate = target.clone()
        if result.is_tree():
            self._write_tree(candidate, rest, result.tree.value())
        else:
            self._write_scalar(candidate, rest, text)
        replace_root_contents(target, candidate)

    def _resume_parts(mut self, result: EffectResult) raises:
        var data_candidate = self.data.clone()
        var out_candidate = self.result.clone()
        var data_touched = False
        var out_touched = False
        for part in result.parts:
            if part.name.byte_length() == 0:
                fail("static", "effect part has an empty target", Optional[XMLform](), self.steps)
            var splice = split_root(part.name)
            var root = splice[0]
            var rest = splice[1]
            if root == "$in" or root == "$msg":
                fail("static", "root '" + root + "' is read-only", Optional[XMLform](), self.steps)
            if root == "$out":
                if part.is_tree():
                    self._write_tree(out_candidate, rest, part.tree.value())
                else:
                    self._write_scalar(out_candidate, rest, part.value.canonical())
                out_touched = True
            else:
                if part.is_tree():
                    self._write_tree(data_candidate, rest, part.tree.value())
                else:
                    self._write_scalar(data_candidate, rest, part.value.canonical())
                data_touched = True
        if data_touched:
            replace_root_contents(self.data, data_candidate)
        if out_touched:
            replace_root_contents(self.result, out_candidate)

    def _write_tree(mut self, candidate: XMLform, rest: String, tree: XMLform) raises:
        if rest.byte_length() == 0:
            replace_root_contents(candidate, tree)
        else:
            graft_path(candidate, rest, tree)
        self._check_committed(candidate, rest)

    def _write_scalar(mut self, candidate: XMLform, rest: String, text: String) raises:
        if rest.byte_length() == 0:
            _ = candidate.setText(text)
        else:
            set_path(candidate, rest, text)
        self._check_committed(candidate, rest)

    def _check_committed(mut self, candidate: XMLform, rest: String) raises:
        var committed = candidate.copy()
        if rest.byte_length() > 0:
            var found = get_path(candidate, rest)
            if not found:
                fail("path", "undefined path '" + rest + "'", Optional[XMLform](), self.steps)
            committed = found.value().copy()
        if committed.toString().byte_length() > self.limits.max_output_bytes:
            fail("limit", "output limit exceeded", Optional[XMLform](), self.steps)

    def resume_fault(mut self, code: String, message: String) raises:
        if self.status != STATUS_EFFECT or not self.pending_effect:
            fail("state", "resume without a pending effect", Optional[XMLform](), self.steps)
        self.pending_effect = Optional[Effect]()
        self.move(STATUS_RUNNING)
        var full = code + ": " + message
        if not self._handle_fault(full, Optional[XMLform]()):
            self._record_fault(full, Optional[XMLform]())

    def edit(mut self, new_program: XMLform) raises:
        try:
            ref old_compiled = self.program_ref[]
            var rules_tree = Optional[XMLform]()
            if old_compiled.rules:
                rules_tree = Optional[XMLform](old_compiled.rules.value().tree.copy())
            var compiled = Program(new_program.copy(), rules_tree, old_compiled.registry[].copy())
            var patches = plan_frame_patches(
                old_compiled.program.tree,
                compiled.program.tree,
                compiled.nodes,
                old_compiled.binding.node_keys,
                compiled.binding.node_keys,
                self.stack,
            )
            self.program_ref = ArcPointer(compiled^)
            self.generation += 1
            for i in range(len(patches)):
                self.stack[i].doc = patches[i].doc
                self.stack[i].block_id = patches[i].block_id
                self.stack[i].owner_id = patches[i].owner_id
                self.stack[i].cursor = patches[i].cursor
                self.stack[i].node_name = patches[i].node_name.copy()
                self.stack[i].target = patches[i].target.copy()
            self.move(STATUS_RUNNING)
        except e:
            self._record_fault(String(e), Optional[XMLform]())
            raise Error(String(e))

    def _restore_cursor(mut self, saved: Frame):
        for i in range(len(self.stack)):
            var fr = self.stack[i].copy()
            if (
                fr.doc == saved.doc
                and fr.block_id == saved.block_id
                and fr.owner_id == saved.owner_id
            ):
                self.stack[i].cursor = saved.cursor
                return

    def _push_try(mut self, sig: Control) raises:
        if not sig.block or not sig.owner:
            fail("state", "missing try signal", Optional[XMLform](), self.steps)
        var block = sig.block.value()
        var owner = sig.owner.value()
        self.stack.append(
            Frame(FR_TRY, sig.doc, block.nodeId(), owner.nodeId(), first_child_id(block))
        )

    def _push_catch(mut self, doc: Int, try_node: XMLform, handler: XMLform) raises:
        self.stack.append(
            Frame(
                FR_CATCH,
                doc,
                handler.nodeId(),
                try_node.nodeId(),
                first_child_id(handler),
            )
        )

    def _push_finally(mut self, doc: Int, try_node: XMLform) raises:
        var handler = child_by_tag(try_node, "FINALLY")
        if not handler:
            return
        self.stack.append(
            Frame(
                FR_FINALLY,
                doc,
                handler.value().nodeId(),
                try_node.nodeId(),
                first_child_id(handler.value()),
            )
        )

    def _finish_try(mut self) raises:
        var top = len(self.stack) - 1
        var fr = self.stack[top].copy()
        var try_node = node_for(self, fr.doc, fr.owner_id)
        _ = self.stack.pop()
        self._push_finally(fr.doc, try_node)

    def _finish_finally(mut self) raises:
        _ = self.stack.pop()
        if not self.unwind_after_finally:
            return
        var message = self.pending_unwind.message.copy()
        var node = Optional[XMLform]()
        if self.pending_unwind.node:
            node = Optional[XMLform](self.pending_unwind.node.value().copy())
        self.pending_unwind = Fault()
        self.unwind_after_finally = False
        self._record_fault(message, node)

    def _handle_fault(mut self, message: String, node: Optional[XMLform]) raises -> Bool:
        var fault = make_fault(message, node, self.steps)
        var i = len(self.stack) - 1
        while i >= 0:
            var kind = self.stack[i].kind
            if kind == FR_TRY or kind == FR_CATCH:
                var fr = self.stack[i].copy()
                var try_node = node_for(self, fr.doc, fr.owner_id)
                if is_catchable(fault.code):
                    for child in try_node.children():
                        if x_tag(child) != "CATCH":
                            continue
                        var catch_code = x_attr(child, "code", "")
                        if catch_code != "*" and catch_code != fault.code:
                            continue
                        if catch_code == "*" and not is_catchable(fault.code):
                            continue
                        set_path(self.data, "err/code", fault.code)
                        set_path(self.data, "err/message", fault.message)
                        set_path(self.data, "err/detail", fault.detail)
                        if fault.line >= 0:
                            set_path(self.data, "err/line", String(fault.line))
                        else:
                            set_path(self.data, "err/line", String(""))
                        if fault.col >= 0:
                            set_path(self.data, "err/col", String(fault.col))
                        else:
                            set_path(self.data, "err/col", String(""))
                        set_path(self.data, "err/tag", fault.tag)
                        while len(self.stack) > i:
                            _ = self.stack.pop()
                        self.pending_unwind = Fault()
                        self.unwind_after_finally = False
                        self._push_catch(fr.doc, try_node, child.copy())
                        return True
                var fin = child_by_tag(try_node, "FINALLY")
                if fin and fault.code != "budget" and fault.code != "limit" and fault.code != "state":
                    while len(self.stack) > i:
                        _ = self.stack.pop()
                    self.pending_unwind = fault^
                    self.unwind_after_finally = True
                    self._push_finally(fr.doc, try_node)
                    return True
            i -= 1
        return False

    def _exhaust_frame(mut self) raises:
        var top = len(self.stack) - 1
        var kind = self.stack[top].kind
        if kind == FR_TRY or kind == FR_CATCH:
            self._finish_try()
            return
        if kind == FR_FINALLY:
            self._finish_finally()
            return
        var rule = frame_rule(kind)
        var action = rule.exhausted
        if action == CTL_POP:
            _ = self.stack.pop()
            if len(self.stack) == 0:
                self.move(STATUS_DONE)
            return
        if action == CTL_GRAPH_FINISH:
            self._finish_graph()
            return
        if action == CTL_LOOP_AGAIN:
            self._advance_loop(kind)
            return
        if action == CTL_RETURN:
            self._return_at(top, Value())
            return
        fail("state", "bad frame exhaustion", Optional[XMLform](), self.steps)

    def _finish_graph(mut self) raises:
        var top = len(self.stack) - 1
        var fr = self.stack[top].copy()
        var node = node_for(self, fr.doc, fr.owner_id)
        var target = fr.target.copy()
        if target.byte_length() > 0 and target not in self.program_ref[].nodes:
            fail("state", "unknown node '" + target + "'", Optional[XMLform](), self.steps)
        if target.byte_length() == 0 and x_tag(node) == "decision":
            fail("rule", "decision selected no next", as_optional(node), self.steps)
        _ = self.stack.pop()
        if target.byte_length() > 0:
            self.enter_node(target)
            return
        self.stack.clear()
        self.move(STATUS_DONE)

    def _advance_loop(mut self, kind: Int) raises:
        var top = len(self.stack) - 1
        if kind == FR_FOREACH:
            var fr = self.stack[top].copy()
            if not fr.local_data:
                fail("state", "missing foreach snapshot", Optional[XMLform](), self.steps)
            fr.counter += 1
            if fr.counter <= fr.end:
                var snapshot = fr.local_data.value()
                replace_path_contents(self.data, fr.var_name, snapshot.child(fr.counter))
                self.stack[top].counter = fr.counter
                self.stack[top].cursor = first_child_id(
                    node_for(self, self.stack[top].doc, self.stack[top].block_id)
                )
            else:
                _ = self.stack.pop()
            return
        if kind == FR_WHILE:
            var owner = node_for(self, self.stack[top].doc, self.stack[top].owner_id)
            if self.eval_bool(x_child(owner, 0)):
                self.stack[top].cursor = first_child_id(
                    node_for(self, self.stack[top].doc, self.stack[top].block_id)
                )
            else:
                _ = self.stack.pop()
            return
        self.stack[top].counter += 1
        if self.stack[top].counter <= self.stack[top].end:
            set_path(
                self.data,
                self.stack[top].var_name,
                String(self.stack[top].counter),
            )
            self.stack[top].cursor = first_child_id(
                node_for(self, self.stack[top].doc, self.stack[top].block_id)
            )
        else:
            _ = self.stack.pop()

    def _push_block(mut self, sig: Control) raises:
        if not sig.block:
            fail("state", "missing block signal", Optional[XMLform](), self.steps)
        var block = sig.block.value()
        var owner_id = block.nodeId()
        if sig.owner:
            owner_id = sig.owner.value().nodeId()
        self.stack.append(
            Frame(FR_BLOCK, sig.doc, block.nodeId(), owner_id, first_child_id(block))
        )

    def _push_loop(mut self, sig: Control) raises:
        if not sig.block or not sig.owner:
            fail("state", "missing loop signal", Optional[XMLform](), self.steps)
        var kind = FR_WHILE
        if sig.kind == SIG_FOR:
            kind = FR_FOR
        if sig.kind == SIG_FOREACH:
            kind = FR_FOREACH
        var block = sig.block.value()
        var owner = sig.owner.value()
        var fr = Frame(
            kind,
            sig.doc,
            block.nodeId(),
            owner.nodeId(),
            first_child_id(block),
        )
        fr.counter = sig.counter
        fr.end = sig.end
        fr.var_name = sig.var_name
        fr.local_data = sig.local_data
        self.stack.append(fr^)

    def _push_call(mut self, sig: Control) raises:
        if not sig.block or not sig.local_data or not sig.caller_data or not sig.input_doc:
            fail("state", "incomplete call signal", Optional[XMLform](), self.steps)
        if self.call_depth >= self.limits.max_call_depth:
            fail("depth", "call depth exceeded", Optional[XMLform](), self.steps)
        var rule = sig.block.value()
        var fr = Frame(
            FR_CALL,
            sig.doc,
            rule.nodeId(),
            rule.nodeId(),
            first_child_id(rule),
        )
        fr.local_data = sig.local_data
        fr.caller_data = sig.caller_data
        fr.input_doc = sig.input_doc
        fr.message_doc = self.message.copy()
        fr.caller_input = self.input.copy()
        fr.caller_message = self.message.copy()
        fr.output_doc = self.result.copy()
        fr.result_written = self.result_written
        fr.into_path = sig.into_path
        self.scope_id += 1
        fr.scope_id = self.scope_id
        self.stack.append(fr^)
        self.data = sig.local_data.value().copy()
        self.input = sig.input_doc.value().copy()
        self.message = XMLform("msg")
        self.result = XMLform("out")
        self.result_written = False
        self.call_depth += 1

    def _halt(mut self) raises:
        self.stack.clear()
        self.move(STATUS_DONE)

    def _suspend(mut self) raises:
        self.move(STATUS_SUSPENDED)

    def _goto(mut self, target: String) raises:
        var i = len(self.stack) - 1
        while i >= 0:
            if self.stack[i].kind == FR_GRAPH:
                if target.byte_length() > 0 and target not in self.program_ref[].nodes:
                    fail("state", "unknown node '" + target + "'", Optional[XMLform](), self.steps)
                self.stack[i].target = target.copy()
                return
            i -= 1
        fail("state", "<next> outside graph node", Optional[XMLform](), self.steps)

    def _return_at(mut self, index: Int, value: Value) raises:
        _ = value
        var fr = self.stack[index].copy()
        if fr.into_path.byte_length() > 0 and self.result_written:
            var parts = split_root(fr.into_path)
            var root = parts[0]
            var rest = parts[1]
            if root == "$in" or root == "$msg":
                fail("static", "root '" + root + "' is read-only", Optional[XMLform](), self.steps)
            var target: XMLform
            if root == "$out":
                target = fr.output_doc.copy()
            else:
                target = fr.caller_data.value().copy()
            if rest.byte_length() == 0:
                replace_root_contents(target, self.result.copy())
            else:
                graft_path(target, rest, self.result.copy())
        if fr.caller_data:
            self.data = fr.caller_data.value().copy()
        if fr.caller_input:
            self.input = fr.caller_input.value().copy()
        if fr.caller_message:
            self.message = fr.caller_message.value().copy()
        self.result = fr.output_doc.copy()
        self.result_written = fr.result_written
        while len(self.stack) > index:
            _ = self.stack.pop()
        self.call_depth -= 1
        if len(self.stack) == 0:
            self.move(STATUS_DONE)

    def _apply_result_signal(mut self, sig: Control) raises:
        if sig.result_path.byte_length() > 0:
            var found = self._read_path(sig.result_path)
            if not found:
                fail(
                    "path",
                    "undefined path '" + sig.result_path + "'",
                    Optional[XMLform](),
                    self.steps,
                )
            var tree = found.value().clone()
            self.charge(tree.subtree_node_count())
            replace_root_contents(self.result, tree)
        elif sig.has_value:
            _ = self.result.setText(sig.value.canonical())
        self.result_written = True

    def _commit_result(mut self, sig: Control) raises:
        self._apply_result_signal(sig)
        self.stack.clear()
        self.move(STATUS_DONE)

    def _unwind(mut self, ctl: Int, sig: Control) raises:
        var i = len(self.stack) - 1
        while i >= 0:
            var rule = frame_rule(self.stack[i].kind)
            var action = rule.catch_action(ctl)
            if action != CTL_NONE:
                if action == CTL_RETURN:
                    if sig.kind == SIG_RETURN:
                        self._apply_result_signal(sig)
                    self._return_at(i, sig.value)
                    return
                if action == CTL_LOOP_EXIT:
                    while len(self.stack) > i:
                        _ = self.stack.pop()
                    return
                while len(self.stack) > i + 1:
                    _ = self.stack.pop()
                self.stack[i].cursor = NONE
                return
            i -= 1
        if ctl == CTL_RETURN:
            fail("rule", "RETURN outside a call", Optional[XMLform](), self.steps)
        fail("rule", "loop control outside a loop", Optional[XMLform](), self.steps)

    def control(mut self, sig: Control) raises:
        var ctl = control_kind(sig.kind)
        if ctl == CTL_NONE:
            return
        if ctl == CTL_PUSH_BLOCK:
            self._push_block(sig)
            return
        if ctl == CTL_PUSH_LOOP:
            self._push_loop(sig)
            return
        if ctl == CTL_PUSH_CALL:
            self._push_call(sig)
            return
        if ctl == CTL_PUSH_TRY:
            self._push_try(sig)
            return
        if ctl == CTL_HALT:
            self._halt()
            return
        if ctl == CTL_SUSPEND:
            self._suspend()
            return
        if ctl == CTL_GOTO:
            self._goto(sig.target)
            return
        if ctl == CTL_RETURN:
            var i = len(self.stack) - 1
            var has_call = False
            while i >= 0:
                if self.stack[i].kind == FR_CALL:
                    has_call = True
                    break
                i -= 1
            if not has_call:
                self._commit_result(sig)
                return
        if ctl == CTL_BREAK or ctl == CTL_CONTINUE or ctl == CTL_RETURN:
            self._unwind(ctl, sig)
            return
        fail("state", "bad control", Optional[XMLform](), self.steps)
