from std.memory import ArcPointer

from mxtree import XMLform
from .common import (
    DEFAULT_FUEL,
    DOC_PROGRAM,
    POS_CLAUSE,
    POS_DECL,
    POS_EXPR,
    POS_STMT,
    SIG_NEXT,
    STATUS_ABORTED,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
    MachineLimits,
    as_optional,
    fail,
    x_attr,
    x_set_text,
    x_tag,
)
from .fault import Fault, status_allows
from .invokables import CAP_ALL, InvokableTable
from .numbers import Value
from .op_spec import OpSpec
from .unit import Symbol, Unit
from .paths import (
    get_path,
    graft_path,
    parse_path,
    replace_path_contents,
    replace_root_contents,
    resolve_write,
    split_root,
)


comptime StmtHandler = def(mut MachineCtx, XMLform) raises thin -> Control
comptime ExprHandler = def(mut MachineCtx, XMLform) raises thin -> Value
comptime Hook = def(mut MachineCtx, XMLform) raises thin -> None
comptime CheckFn = def(mut CheckCtx, XMLform) raises thin -> None
comptime SymbolSourceFn = def(Unit, Int) raises thin -> List[Symbol]


def noop_stmt(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    _ = ctx
    _ = node
    return Control(SIG_NEXT)


def noop_expr(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    _ = ctx
    _ = node
    return Value()


def noop_hook(mut ctx: MachineCtx, node: XMLform) raises:
    _ = ctx
    _ = node


def noop_check(mut ctx: CheckCtx, node: XMLform) raises:
    _ = ctx
    _ = node


struct Control(Copyable, Movable):
    var kind: Int
    var block: Optional[XMLform]
    var owner: Optional[XMLform]
    var doc: Int
    var counter: Int
    var end: Int
    var var_name: String
    var local_data: Optional[XMLform]
    var caller_data: Optional[XMLform]
    var input_doc: Optional[XMLform]
    var into_path: String
    var value: Value
    var target: String
    var result_path: String
    var result_written: Bool
    var has_value: Bool

    def __init__(out self, kind: Int):
        self.kind = kind
        self.block = Optional[XMLform]()
        self.owner = Optional[XMLform]()
        self.doc = DOC_PROGRAM
        self.counter = 0
        self.end = 0
        self.var_name = String("")
        self.local_data = Optional[XMLform]()
        self.caller_data = Optional[XMLform]()
        self.input_doc = Optional[XMLform]()
        self.into_path = String("")
        self.value = Value()
        self.target = String("")
        self.result_path = String("")
        self.result_written = False
        self.has_value = False


def make_effect_id(
    scope: Int, generation: Int, effect_seq: Int, request: XMLform
) raises -> String:
    return (
        String(scope)
        + String(":")
        + String(generation)
        + String(":")
        + String(effect_seq)
        + String(":")
        + x_attr(request, "id", "")
    )


struct Effect(Movable):
    var request: XMLform
    var into: String
    var scope: Int
    var generation: Int
    var effect_id: String
    var effect_seq: Int

    def __init__(
        out self,
        request: XMLform,
        into: String,
        scope: Int = -1,
        generation: Int = -1,
        effect_id: String = "",
        effect_seq: Int = 0,
    ):
        self.request = request.copy()
        self.into = into.copy()
        self.scope = scope
        self.generation = generation
        self.effect_id = effect_id.copy()
        self.effect_seq = effect_seq


def copy_effect(e: Effect) raises -> Effect:
    return Effect(
        e.request.copy(),
        e.into.copy(),
        e.scope,
        e.generation,
        e.effect_id.copy(),
        e.effect_seq,
    )


def copy_fault(f: Fault) raises -> Fault:
    var out = Fault()
    out.code = f.code.copy()
    out.subcode = f.subcode.copy()
    out.message = f.message.copy()
    out.detail = f.detail.copy()
    out.line = f.line
    out.col = f.col
    out.tag = f.tag.copy()
    out.step = f.step
    if f.node:
        out.node = Optional[XMLform](f.node.value().copy())
    return out^


struct CheckCtx(Movable):
    var rule_params: Dict[String, String]
    var in_loop: Bool
    var in_rule: Bool
    var nodes: Dict[String, XMLform]
    var invokable: InvokableTable
    var allowed_caps: Int

    def __init__(out self):
        self.rule_params = Dict[String, String]()
        self.in_loop = False
        self.in_rule = False
        self.nodes = Dict[String, XMLform]()
        self.invokable = InvokableTable()
        self.allowed_caps = CAP_ALL


struct LegacyOpSpec(Copyable, Movable):
    var tag: String
    var pos: Int
    var attrs: String
    var grammar: String
    var op: Int
    var check: Int
    var stmt: StmtHandler
    var expr: ExprHandler
    var before: Hook
    var after: Hook

    def __init__(
        out self,
        tag: String,
        pos: Int,
        attrs: String,
        grammar: String,
        op: Int = -1,
        check: Int = -1,
        stmt: StmtHandler = noop_stmt,
        expr: ExprHandler = noop_expr,
        before: Hook = noop_hook,
        after: Hook = noop_hook,
    ):
        self.tag = tag.copy()
        self.pos = pos
        self.attrs = attrs.copy()
        self.grammar = grammar.copy()
        self.op = op
        self.check = check
        self.stmt = stmt
        self.expr = expr
        self.before = before
        self.after = after


struct FrozenRegistry(Copyable, Movable):
    var op_table: List[OpSpec]
    var native_table: InvokableTable
    var op_fingerprint: String
    var native_fingerprint: String
    var allowed_caps: Int
    var effect_table: List[String]
    var symbol_sources: List[SymbolSourceFn]

    def __init__(
        out self,
        op_table: List[OpSpec],
        native_table: InvokableTable,
        op_fingerprint: String,
        native_fingerprint: String,
        allowed_caps: Int,
        effect_table: List[String],
        symbol_sources: List[SymbolSourceFn],
    ):
        self.op_table = op_table.copy()
        self.native_table = native_table.copy()
        self.op_fingerprint = op_fingerprint.copy()
        self.native_fingerprint = native_fingerprint.copy()
        self.allowed_caps = allowed_caps
        self.effect_table = effect_table.copy()
        self.symbol_sources = symbol_sources.copy()

    def op_id(self, tag: String) -> Int:
        var lo = 0
        var hi = len(self.op_table)
        while lo < hi:
            var mid = (lo + hi) // 2
            var current = self.op_table[mid].tag
            if current == tag:
                return mid
            if current < tag:
                lo = mid + 1
            else:
                hi = mid
        return -1

    def effect_id(self, tag: String) -> Int:
        for i in range(len(self.effect_table)):
            if self.effect_table[i] == tag:
                return i
        return -1


def _sort_ops(mut specs: List[OpSpec]):
    for i in range(len(specs)):
        for j in range(i + 1, len(specs)):
            if specs[j].tag < specs[i].tag:
                var tmp = specs[i].copy()
                specs[i] = specs[j].copy()
                specs[j] = tmp.copy()


def fnv1a(text: String) -> String:
    var h: UInt64 = 14695981039346656037
    for b in text.bytes():
        h ^= UInt64(b)
        h *= 1099511628211
    return String(h)


def op_fingerprint(specs: List[LegacyOpSpec]) -> String:
    var s = String("")
    for spec in specs:
        s += spec.tag + "\x1f" + String(spec.pos) + "\x1f" + spec.attrs
        s += "\x1f" + spec.grammar + "\x1f" + String(spec.op)
        s += "\x1f" + String(spec.check) + "\x1e"
    return fnv1a(s)


def op_fingerprint(specs: List[OpSpec]) -> String:
    var s = String("")
    for spec in specs:
        s += spec.tag + "\x1f" + spec.attrs + "\x1f" + spec.grammar + "\x1e"
    return fnv1a(s)


struct Registry(Copyable, Movable):
    var target_specs: List[OpSpec]
    var specs: List[LegacyOpSpec]
    var stmt_specs: List[LegacyOpSpec]
    var expr_specs: List[LegacyOpSpec]
    var spec_ids: Dict[String, Int]
    var stmt_ids: Dict[String, Int]
    var expr_ids: Dict[String, Int]
    var checks: List[CheckFn]
    var invokable: InvokableTable
    var allowed_caps: Int
    var effect_names: List[String]
    var symbol_sources: List[SymbolSourceFn]

    def __init__(out self):
        self.target_specs = List[OpSpec]()
        self.specs = List[LegacyOpSpec]()
        self.stmt_specs = List[LegacyOpSpec]()
        self.expr_specs = List[LegacyOpSpec]()
        self.spec_ids = Dict[String, Int]()
        self.stmt_ids = Dict[String, Int]()
        self.expr_ids = Dict[String, Int]()
        self.checks = List[CheckFn]()
        self.invokable = InvokableTable()
        self.allowed_caps = CAP_ALL
        self.effect_names = List[String]()
        self.symbol_sources = List[SymbolSourceFn]()

    def __init__(out self, invokable: InvokableTable, allowed_caps: Int):
        self.target_specs = List[OpSpec]()
        self.specs = List[LegacyOpSpec]()
        self.stmt_specs = List[LegacyOpSpec]()
        self.expr_specs = List[LegacyOpSpec]()
        self.spec_ids = Dict[String, Int]()
        self.stmt_ids = Dict[String, Int]()
        self.expr_ids = Dict[String, Int]()
        self.checks = List[CheckFn]()
        self.invokable = invokable.copy()
        self.allowed_caps = allowed_caps
        self.effect_names = List[String]()
        self.symbol_sources = List[SymbolSourceFn]()

    def register_check(mut self, check: CheckFn) -> Int:
        var id = len(self.checks)
        self.checks.append(check)
        return id

    def add_spec(mut self, spec: LegacyOpSpec):
        self.spec_ids[spec.tag] = len(self.specs)
        self.specs.append(spec.copy())

    def register_stmt(
        mut self,
        tag: String,
        attrs: String,
        grammar: String,
        handler: StmtHandler,
        check: Int = -1,
        before: Hook = noop_hook,
        after: Hook = noop_hook,
    ) -> Int:
        var op = len(self.stmt_specs)
        var spec = LegacyOpSpec(
            tag,
            POS_STMT,
            attrs,
            grammar,
            op,
            check,
            handler,
            noop_expr,
            before,
            after,
        )
        self.add_spec(spec)
        self.stmt_specs.append(spec.copy())
        self.stmt_ids[tag] = op
        return op

    def register_expr(
        mut self,
        tag: String,
        attrs: String,
        grammar: String,
        handler: ExprHandler,
        check: Int = -1,
        before: Hook = noop_hook,
        after: Hook = noop_hook,
    ) -> Int:
        var op = len(self.expr_specs)
        var spec = LegacyOpSpec(
            tag,
            POS_EXPR,
            attrs,
            grammar,
            op,
            check,
            noop_stmt,
            handler,
            before,
            after,
        )
        self.add_spec(spec)
        self.expr_specs.append(spec.copy())
        self.expr_ids[tag] = op
        return op

    def register_decl(mut self, tag: String, attrs: String, grammar: String, check: Int = -1):
        self.add_spec(LegacyOpSpec(tag, POS_DECL, attrs, grammar, -1, check))

    def register_clause(mut self, tag: String, attrs: String, grammar: String, check: Int = -1):
        self.add_spec(LegacyOpSpec(tag, POS_CLAUSE, attrs, grammar, -1, check))

    def register_effect(mut self, tag: String) -> Int:
        for i in range(len(self.effect_names)):
            if self.effect_names[i] == tag:
                return i
        var id = len(self.effect_names)
        self.effect_names.append(tag.copy())
        return id

    def register_op(mut self, spec: OpSpec):
        self.target_specs.append(spec.copy())

    def register_symbol_source(mut self, source: SymbolSourceFn):
        self.symbol_sources.append(source)

    def freeze(self) raises -> FrozenRegistry:
        var op_table = self.target_specs.copy()
        _sort_ops(op_table)
        for i in range(len(op_table)):
            if i > 0 and op_table[i - 1].tag == op_table[i].tag:
                raise Error("duplicate mxlang::OpSpec tag '" + op_table[i].tag + "'")
        return FrozenRegistry(
            op_table.copy(),
            self.invokable.copy(),
            op_fingerprint(op_table),
            fnv1a(String(self.allowed_caps)),
            self.allowed_caps,
            self.effect_names.copy(),
            self.symbol_sources.copy(),
        )

    def spec(self, tag: String) raises -> Optional[LegacyOpSpec]:
        if tag in self.spec_ids:
            return Optional[LegacyOpSpec](self.specs[self.spec_ids[tag]].copy())
        return None

    def stmt_op(self, tag: String) raises -> Int:
        if tag in self.stmt_ids:
            return self.stmt_ids[tag]
        return -1

    def expr_op(self, tag: String) raises -> Int:
        if tag in self.expr_ids:
            return self.expr_ids[tag]
        return -1


struct MachineCtx(Movable):
    var registry: ArcPointer[Registry]
    var data: XMLform
    var input: XMLform
    var message: XMLform
    var result: XMLform
    var result_written: Bool
    var output: List[String]
    var output_bytes: Int
    var steps: Int
    var expr_steps: Int
    var fuel: Int
    var status: Int
    var pending_effect: Optional[Effect]
    var call_depth: Int
    var eval_doc: Int
    var scope_id: Int
    var generation: Int
    var effect_seq: Int
    var fault: Fault
    var limits: MachineLimits
    var rule_defs: Dict[String, XMLform]

    def __init__(out self, registry: ArcPointer[Registry], data: XMLform) raises:
        self.registry = registry
        self.data = data.copy()
        self.input = XMLform("in")
        self.message = XMLform("msg")
        self.result = XMLform("out")
        self.result_written = False
        self.output = List[String]()
        self.output_bytes = 0
        self.steps = 0
        self.expr_steps = 0
        self.fuel = DEFAULT_FUEL
        self.status = STATUS_RUNNING
        self.pending_effect = Optional[Effect]()
        self.call_depth = 0
        self.eval_doc = DOC_PROGRAM
        self.scope_id = -1
        self.generation = -1
        self.effect_seq = 0
        self.fault = Fault()
        self.limits = MachineLimits()
        self.rule_defs = Dict[String, XMLform]()

    def move(mut self, to: Int) raises:
        if to == self.status:
            return
        if not status_allows(self.status, to):
            raise Error(
                "state: illegal machine transition "
                + String(self.status)
                + " -> "
                + String(to)
            )
        self.status = to
        if to == STATUS_RUNNING:
            self.fault = Fault()

    def charge(mut self, n: Int) raises:
        if self.fuel < n:
            fail("budget", "fuel exhausted", Optional[XMLform](), self.steps)
        self.fuel -= n

    def root_doc(mut self, path: String) raises -> Tuple[XMLform, String]:
        var parts = split_root(path)
        var root = parts[0]
        var rest = parts[1]
        if root == "$in":
            return self.input.copy(), rest^
        if root == "$msg":
            return self.message.copy(), rest^
        if root == "$out":
            return self.result.copy(), rest^
        return self.data.copy(), rest^

    def read(mut self, path: String) raises -> Optional[XMLform]:
        var pair = self.root_doc(path)
        var doc = pair[0]
        var rest = pair[1]
        if rest.byte_length() == 0:
            return as_optional(doc.copy())
        return get_path(doc, rest)

    def require_writable(mut self, path: String) raises -> Tuple[XMLform, String]:
        var parts = split_root(path)
        var root = parts[0]
        var rest = parts[1]
        if root == "$in" or root == "$msg":
            fail("static", "root '" + root + "' is read-only", Optional[XMLform](), self.steps)
        var doc: XMLform
        if root == "$out":
            doc = self.result.copy()
        else:
            doc = self.data.copy()
        return doc^, rest^

    def resolve(mut self, path: String) raises -> XMLform:
        var pair = self.require_writable(path)
        var doc = pair[0]
        var rest = pair[1]
        if rest.byte_length() == 0:
            return doc^
        return resolve_write(doc, rest)

    def write_text(mut self, path: String, value: String) raises:
        var target = self.resolve(path)
        x_set_text(target, value)

    def replace_contents(mut self, path: String, source: XMLform) raises:
        var pair = self.require_writable(path)
        var doc = pair[0]
        var rest = pair[1]
        if rest.byte_length() == 0:
            replace_root_contents(doc, source)
        else:
            replace_path_contents(doc, rest, source)

    def graft(mut self, path: String, source: XMLform) raises:
        var pair = self.require_writable(path)
        var doc = pair[0]
        var rest = pair[1]
        if rest.byte_length() == 0:
            replace_root_contents(doc, source)
        else:
            graft_path(doc, rest, source)

    def eval(mut self, node: XMLform) raises -> Value:
        self.charge(1)
        self.expr_steps += 1
        var tag = x_tag(node)
        var op = self.registry[].expr_op(tag)
        if op < 0:
            fail("static", "unbound expression tag <" + tag + ">", as_optional(node), self.steps)
        var handler = self.registry[].expr_specs[op].expr
        return handler(self, node)

    def eval_bool(mut self, node: XMLform) raises -> Bool:
        return self.eval(node).as_bool()

    def eval_int(mut self, node: XMLform) raises -> Int:
        return self.eval(node).as_int()

    def dispatch_stmt(mut self, node: XMLform) raises -> Control:
        var tag = x_tag(node)
        var op = self.registry[].stmt_op(tag)
        if op < 0:
            fail("static", "unbound statement tag <" + tag + ">", as_optional(node), self.steps)
        var spec = self.registry[].stmt_specs[op].copy()
        spec.before(self, node)
        var sig = spec.stmt(self, node)
        spec.after(self, node)
        return sig^

    def yield_effect(mut self, request: XMLform, into: String) raises:
        if self.status != STATUS_RUNNING:
            fail("state", "effect yielded from a non-running machine", Optional[XMLform](), self.steps)
        if into.byte_length() > 0:
            var parts = split_root(into)
            var root = parts[0]
            var rest = parts[1]
            if root == "$in" or root == "$msg":
                fail("path", "root '" + root + "' is read-only", Optional[XMLform](), self.steps)
            if rest.byte_length() > 0:
                _ = parse_path(rest)
        var effect_seq = self.effect_seq
        self.effect_seq += 1
        self.pending_effect = Optional[Effect](
            Effect(
                request,
                into,
                self.scope_id,
                self.generation,
                make_effect_id(self.scope_id, self.generation, effect_seq, request),
                effect_seq,
            )
        )
        self.move(STATUS_EFFECT)
