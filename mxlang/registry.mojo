# `mxlang::Registry`: authoring-time tag set; `freeze()` produces the runtime
# `FrozenRegistry` (dense op table + native table + effect names + fingerprints).
from mxtree import XMLform
from .capability import CAP_ALL
from .invokables import Invokable, InvokableTable, NativeSpec, native_spec
from .op_spec import OpSpec
from .unit import Symbol, Unit


comptime SymbolSourceFn = def(Unit, Int) raises thin -> List[Symbol]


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


def op_fingerprint(specs: List[OpSpec]) -> String:
    var s = String("")
    for spec in specs:
        s += spec.tag + "\x1f" + spec.attrs + "\x1f" + spec.grammar + "\x1e"
    return fnv1a(s)


struct Registry(Copyable, Movable):
    var target_specs: List[OpSpec]
    var invokable: InvokableTable
    var native_specs: List[NativeSpec]
    var allowed_caps: Int
    var effect_names: List[String]
    var symbol_sources: List[SymbolSourceFn]

    def __init__(out self):
        self.target_specs = List[OpSpec]()
        self.invokable = InvokableTable()
        self.native_specs = List[NativeSpec]()
        self.allowed_caps = CAP_ALL
        self.effect_names = List[String]()
        self.symbol_sources = List[SymbolSourceFn]()

    def __init__(out self, invokable: InvokableTable, allowed_caps: Int):
        self.target_specs = List[OpSpec]()
        self.invokable = invokable.copy()
        self.native_specs = List[NativeSpec]()
        self.allowed_caps = allowed_caps
        self.effect_names = List[String]()
        self.symbol_sources = List[SymbolSourceFn]()

    def register_effect(mut self, tag: String) -> Int:
        for i in range(len(self.effect_names)):
            if self.effect_names[i] == tag:
                return i
        var id = len(self.effect_names)
        self.effect_names.append(tag.copy())
        return id

    def register_op(mut self, spec: OpSpec):
        self.target_specs.append(spec.copy())

    def register_native(mut self, spec: NativeSpec):
        self.native_specs.append(spec.copy())

    def register_native[N: Invokable](mut self):
        self.native_specs.append(native_spec[N]())

    def register_symbol_source(mut self, source: SymbolSourceFn):
        self.symbol_sources.append(source)

    def freeze(self) raises -> FrozenRegistry:
        var op_table = self.target_specs.copy()
        _sort_ops(op_table)
        for i in range(len(op_table)):
            if i > 0 and op_table[i - 1].tag == op_table[i].tag:
                raise Error("duplicate mxlang::OpSpec tag '" + op_table[i].tag + "'")
        var native_entries = self.invokable.entries.copy()
        for i in range(len(self.native_specs)):
            native_entries.append(self.native_specs[i].copy())
        var native_table = InvokableTable(native_entries^)
        return FrozenRegistry(
            op_table.copy(),
            native_table,
            op_fingerprint(op_table),
            fnv1a(String(self.allowed_caps)),
            self.allowed_caps,
            self.effect_names.copy(),
            self.symbol_sources.copy(),
        )
