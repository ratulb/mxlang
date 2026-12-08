# `mxlang::TagCtx`: kernel-provided context for tag-owned methods.
# Tags never reach into `Machine`; they use this context for evaluation,
# path access, fuel/step facts, and the current scope handle.

from mxtree import XMLform

from .effect import Effect
from .effect_result import EffectResult
from .capability import FrozenCapabilities
from .invokables import InvokableTable
from .limits import DEFAULT_MAX_OUTPUT_BYTES
from .native_ctx import NativeCtx
from .numbers import Value
from .paths import PathStep, parse_path, split_root
from .scope import ScopeTable
from .unit import Symbol, Unit


comptime EvalChildFn = def(mut TagCtx, XMLform) raises thin -> Value
comptime ReadPathFn = def(mut TagCtx, String) raises thin -> Optional[XMLform]
comptime WritePathFn = def(mut TagCtx, String, XMLform) raises thin -> None


def noop_eval_child(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    _ = node
    return Value()


def noop_read_path(mut ctx: TagCtx, path: String) raises -> Optional[XMLform]:
    _ = ctx
    _ = path
    return Optional[XMLform]()


def noop_write_path(mut ctx: TagCtx, path: String, tree: XMLform) raises:
    _ = ctx
    _ = path
    _ = tree


struct PathCacheEntry(Copyable, Movable):
    var key: String
    var steps: List[PathStep]

    def __init__(out self, key: String, steps: List[PathStep]):
        self.key = key.copy()
        self.steps = steps.copy()


struct TagCtx(Movable):
    var scope: Int
    var steps: Int
    var fuel: Int
    var data: XMLform
    var input: XMLform
    var message: XMLform
    var out_doc: XMLform
    var eval_child: EvalChildFn
    var read_path: ReadPathFn
    var write_path: WritePathFn
    var effect_seq: Int
    var pending_effect: Optional[Effect]
    var effect_result: Optional[EffectResult]
    var unit: Optional[Unit]
    var eval_ops: List[EvalChildFn]
    var fault_code: String
    var fault_subcode: String
    var has_return: Bool
    var return_value: Value
    var has_return_tree: Bool
    var return_tree: Optional[XMLform]
    var has_call_tree: Bool
    var call_tree: Optional[XMLform]
    var has_call_value: Bool
    var call_value: Value
    var natives: Optional[InvokableTable]
    var allowed_caps: FrozenCapabilities
    var effect_names: List[String]
    var call_unit: Int
    var symbols: List[Symbol]
    var scopes: ScopeTable
    var blobs: List[XMLform]
    var output: List[String]
    var output_bytes: Int
    var max_output_bytes: Int
    var path_cache: List[PathCacheEntry]
    var ancestors: List[String]

    def __init__(
        out self,
        var data: XMLform,
        eval_child: EvalChildFn = noop_eval_child,
        read_path: ReadPathFn = noop_read_path,
        write_path: WritePathFn = noop_write_path,
        scope: Int = 0,
        steps: Int = 0,
        fuel: Int = 0,
        effect_seq: Int = 0,
        max_output_bytes: Int = DEFAULT_MAX_OUTPUT_BYTES,
    ) raises:
        self.scope = scope
        self.steps = steps
        self.fuel = fuel
        self.data = data^
        self.input = XMLform("in")
        self.message = XMLform("msg")
        self.out_doc = XMLform("out")
        self.eval_child = eval_child
        self.read_path = read_path
        self.write_path = write_path
        self.effect_seq = effect_seq
        self.pending_effect = Optional[Effect]()
        self.effect_result = Optional[EffectResult]()
        self.unit = Optional[Unit]()
        self.eval_ops = List[EvalChildFn]()
        self.fault_code = String("")
        self.fault_subcode = String("")
        self.has_return = False
        self.return_value = Value()
        self.has_return_tree = False
        self.return_tree = Optional[XMLform]()
        self.has_call_tree = False
        self.call_tree = Optional[XMLform]()
        self.has_call_value = False
        self.call_value = Value()
        self.natives = Optional[InvokableTable]()
        self.allowed_caps = FrozenCapabilities()
        self.effect_names = List[String]()
        self.call_unit = -1
        self.symbols = List[Symbol]()
        self.scopes = ScopeTable()
        self.blobs = List[XMLform]()
        self.output = List[String]()
        self.output_bytes = 0
        self.max_output_bytes = max_output_bytes
        self.path_cache = List[PathCacheEntry]()
        self.ancestors = List[String]()

    def set_code(
        mut self,
        var unit: Unit,
        var eval_ops: List[EvalChildFn],
        symbols: List[Symbol],
        var natives: InvokableTable,
        allowed_caps: FrozenCapabilities,
        effect_names: List[String],
    ):
        # One atomic install: these fields are one generation's code and must
        # never be observed half-replaced.
        self.unit = Optional[Unit](unit^)
        self.eval_ops = eval_ops^
        self.symbols = symbols.copy()
        self.natives = Optional[InvokableTable](natives^)
        self.allowed_caps = allowed_caps.copy()
        self.effect_names = effect_names.copy()
        self.call_unit = -1

    def effect_kind(self, name: String) raises -> Int:
        for i in range(len(self.effect_names)):
            if self.effect_names[i] == name:
                return i
        raise Error("mxlang::TagCtx unknown effect '" + name + "'")

    def bind_native(mut self, name: String) raises -> Int:
        if not self.natives:
            raise Error("mxlang::TagCtx no native table")
        return self.natives.unsafe_value().bind(name)

    def native_caps(mut self, id: Int) raises -> List[String]:
        if not self.natives:
            raise Error("mxlang::TagCtx no native table")
        return self.natives.unsafe_value().caps(id)

    def native_effect(mut self, id: Int) raises -> Bool:
        if not self.natives:
            raise Error("mxlang::TagCtx no native table")
        return self.natives.unsafe_value().effect(id)

    def invoke_native(
        mut self, id: Int, input: XMLform, output: XMLform, ctx: NativeCtx
    ) raises:
        if not self.natives:
            raise Error("mxlang::TagCtx no native table")
        self.natives.unsafe_value().invoke(id, input, output, ctx)

    def set_unit(mut self, var unit: Unit):
        self.unit = Optional[Unit](unit^)

    def push_blob(mut self, tree: XMLform) raises -> Int:
        self.blobs.append(tree.clone())
        return len(self.blobs) - 1

    def push_data_swap(mut self) raises -> Int:
        self.blobs.append(self.data.copy())
        self.data = XMLform("data")
        return len(self.blobs) - 1

    def push_input_swap(mut self) raises -> Int:
        self.blobs.append(self.input.copy())
        self.input = XMLform("in")
        return len(self.blobs) - 1

    def push_result_swap(mut self) raises -> Int:
        self.blobs.append(self.out_doc.copy())
        self.out_doc = XMLform("out")
        return len(self.blobs) - 1

    def blob(self, index: Int) raises -> XMLform:
        if index < 0 or index >= len(self.blobs):
            raise Error("mxlang::TagCtx bad blob index " + String(index))
        return self.blobs[index].copy()

    def drop_blob(mut self, index: Int) raises:
        if index >= 0 and index < len(self.blobs):
            self.blobs[index] = XMLform("dropped")

    def open_scope(mut self) -> Int:
        return self.scopes.open(self.scope)

    def bind_scope(mut self, handle: Int, name: String, value: Value):
        self.scopes.bind(handle, name, value)

    def lookup_scope(self, name: String) -> Optional[Value]:
        return self.scopes.lookup(self.scope, name)

    def close_scope(mut self, handle: Int):
        self.scopes.close(handle)

    def take_call_unit(mut self) -> Int:
        var unit = self.call_unit
        self.call_unit = -1
        return unit

    def set_call_value(mut self, value: Value):
        self.has_call_value = True
        self.call_value = value.copy()

    def call_result(self) raises -> Value:
        if not self.has_call_value:
            raise Error("mxlang::TagCtx no call value")
        return self.call_value.copy()

    def _eval_op(mut self, node_id: Int) raises -> Int:
        if not self.unit:
            raise Error("mxlang::TagCtx eval without a unit")
        ref unit = self.unit.unsafe_value()
        if node_id < 0 or node_id >= len(unit.binding):
            raise Error("mxlang::TagCtx bad eval node " + String(node_id))
        return unit.binding[node_id]

    def eval(mut self, node: XMLform) raises -> Value:
        if len(self.eval_ops) > 0:
            var op = self._eval_op(node.nodeId())
            if op < 0 or op >= len(self.eval_ops):
                raise Error("mxlang::TagCtx bad eval op " + String(op))
            return self.eval_ops[op](self, node)
        return self.eval_child(self, node)

    def eval_bool(mut self, node: XMLform) raises -> Bool:
        return self.eval(node).as_bool()

    def eval_int(mut self, node: XMLform) raises -> Int:
        return self.eval(node).as_int()

    def cached_steps(mut self, path: String) raises -> List[PathStep]:
        for i in range(len(self.path_cache)):
            if self.path_cache[i].key == path:
                return self.path_cache[i].steps.copy()
        var steps = parse_path(path)
        self.path_cache.append(PathCacheEntry(path, steps.copy()))
        return steps^

    def cached_attr(mut self, path: String) raises -> String:
        var parts = split_root(path)
        if parts[1].byte_length() == 0:
            return String("")
        var steps = self.cached_steps(parts[1])
        if len(steps) == 0:
            return String("")
        return steps[len(steps) - 1].attr.copy()

    def read(mut self, path: String) raises -> Optional[XMLform]:
        return self.read_path(self, path)

    def write(mut self, path: String, tree: XMLform) raises:
        self.write_path(self, path, tree)

    def emit(mut self, kind: Int, payload: XMLform):
        var effect = Effect(kind, payload, self.effect_seq)
        self.effect_seq += 1
        self.pending_effect = Optional[Effect](effect^)

    def take_effect(mut self) raises -> Effect:
        if not self.pending_effect:
            raise Error("mxlang::TagCtx no pending effect")
        var effect = self.pending_effect.value().copy()
        self.pending_effect = Optional[Effect]()
        return effect^

    def emit(mut self, text: String) raises:
        if self.output_bytes + text.byte_length() > self.max_output_bytes:
            raise Error("limit: output limit exceeded")
        self.output.append(text)
        self.output_bytes += text.byte_length()

    def output_text(self) -> String:
        return String("").join(self.output)

    def set_return(mut self, value: Value):
        self.has_return = True
        self.return_value = value.copy()

    def set_return_tree(mut self, tree: XMLform) raises:
        self.has_return_tree = True
        self.return_tree = Optional[XMLform](tree.clone())

    def returned_tree(self) raises -> XMLform:
        if not self.has_return_tree:
            raise Error("mxlang::TagCtx no return tree")
        return self.return_tree.value().clone()

    def set_call_tree(mut self, tree: XMLform) raises:
        self.has_call_tree = True
        self.call_tree = Optional[XMLform](tree.clone())

    def call_tree_value(self) raises -> XMLform:
        if not self.has_call_tree:
            raise Error("mxlang::TagCtx no call tree")
        return self.call_tree.value().clone()

    def returned_value(self) raises -> Value:
        if not self.has_return:
            raise Error("mxlang::TagCtx no return value")
        return self.return_value.copy()

    def set_result(mut self, result: EffectResult):
        self.effect_result = Optional[EffectResult](result.copy())

    def result(self) raises -> EffectResult:
        if not self.effect_result:
            raise Error("mxlang::TagCtx no effect result")
        return self.effect_result.value().copy()
