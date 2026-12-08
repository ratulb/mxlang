# `mxlang::Registry`: authoring-time tag set; `freeze()` produces the runtime
# `FrozenRegistry` (dense op table + native table + effect names + fingerprints
# + the frozen capability assignment).
from .capability import (
    Capability,
    CapabilitySet,
    FrozenCapabilities,
    all_capabilities,
    freeze_capabilities,
)
from .common import fnv1a
from .invokables import Invokable, InvokableTable, NativeSpec, native_spec
from .op_spec import OpEntry, OpSpec
from .unit import Symbol, Unit


comptime SymbolSourceFn = def(Unit, Int) raises thin -> List[Symbol]


struct FrozenRegistry(Copyable, Movable):
    var op_table: List[OpSpec]
    var op_entries: List[OpEntry]
    var native_table: InvokableTable
    var op_fingerprint: String
    var native_fingerprint: String
    var effect_fingerprint: String
    var allowed_caps: FrozenCapabilities
    var effect_table: List[String]
    var symbol_sources: List[SymbolSourceFn]

    def __init__(
        out self,
        op_table: List[OpSpec],
        op_entries: List[OpEntry],
        native_table: InvokableTable,
        op_fingerprint: String,
        native_fingerprint: String,
        effect_fingerprint: String,
        allowed_caps: FrozenCapabilities,
        effect_table: List[String],
        symbol_sources: List[SymbolSourceFn],
    ):
        self.op_table = op_table.copy()
        self.op_entries = op_entries.copy()
        self.native_table = native_table.copy()
        self.op_fingerprint = op_fingerprint.copy()
        self.native_fingerprint = native_fingerprint.copy()
        self.effect_fingerprint = effect_fingerprint.copy()
        self.allowed_caps = allowed_caps.copy()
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

    def capability_bit(self, name: String) raises -> Int:
        return self.allowed_caps.bit_for(name)


def _sort_ops(mut specs: List[OpSpec]):
    for i in range(len(specs)):
        for j in range(i + 1, len(specs)):
            if specs[j].tag < specs[i].tag:
                var tmp = specs[i].copy()
                specs[i] = specs[j].copy()
                specs[j] = tmp.copy()


def op_fingerprint(specs: List[OpSpec]) -> String:
    var s = String("")
    for spec in specs:
        s += (
            spec.tag
            + "\x1f"
            + spec.attrs
            + "\x1f"
            + spec.grammar
            + "\x1f"
            + spec.provider
            + "\x1f"
            + spec.version
            + "\x1e"
        )
    return fnv1a(s)


def native_fingerprint(
    entries: List[NativeSpec], caps: FrozenCapabilities
) -> String:
    var s = String("")
    for entry in entries:
        var flag = String("0")
        if entry.is_effect:
            flag = String("1")
        s += (
            entry.name
            + "\x1f"
            + ",".join(entry.caps)
            + "\x1f"
            + flag
            + "\x1e"
        )
    s += "\x1f" + String(caps.allowed)
    for name in caps.names:
        s += "\x1f" + name
    return fnv1a(s)


def effect_fingerprint(names: List[String]) -> String:
    var s = String("")
    for name in names:
        s += name + "\x1e"
    return fnv1a(s)


def verify_fingerprints(frozen: FrozenRegistry) raises:
    if frozen.op_fingerprint != op_fingerprint(frozen.op_table):
        raise Error("static: op fingerprint mismatch")
    if frozen.native_fingerprint != native_fingerprint(
        frozen.native_table.entries, frozen.allowed_caps
    ):
        raise Error("static: native fingerprint mismatch")
    if frozen.effect_fingerprint != effect_fingerprint(frozen.effect_table):
        raise Error("static: effect fingerprint mismatch")


struct Registry(Copyable, Movable):
    var target_specs: List[OpSpec]
    var invokable: InvokableTable
    var native_specs: List[NativeSpec]
    var declared_caps: CapabilitySet
    var allowed_caps: CapabilitySet
    var effect_names: List[String]
    var symbol_sources: List[SymbolSourceFn]
    var provider: String
    var provider_version: String

    def __init__(out self):
        self.target_specs = List[OpSpec]()
        self.invokable = InvokableTable()
        self.native_specs = List[NativeSpec]()
        self.declared_caps = CapabilitySet()
        self.allowed_caps = all_capabilities()
        self.effect_names = List[String]()
        self.symbol_sources = List[SymbolSourceFn]()
        self.provider = String("")
        self.provider_version = String("")

    def __init__(
        out self, invokable: InvokableTable, allowed_caps: CapabilitySet
    ):
        self.target_specs = List[OpSpec]()
        self.invokable = invokable.copy()
        self.native_specs = List[NativeSpec]()
        self.declared_caps = CapabilitySet()
        self.allowed_caps = allowed_caps.copy()
        self.effect_names = List[String]()
        self.symbol_sources = List[SymbolSourceFn]()
        self.provider = String("")
        self.provider_version = String("")

    def set_provider(mut self, name: String, version: String):
        self.provider = name.copy()
        self.provider_version = version.copy()

    def register_capability(mut self, var capability: Capability) raises:
        for cap in self.declared_caps.caps:
            if cap.name == capability.name:
                raise Error("capability: duplicate '" + capability.name + "'")
        self.declared_caps.add(capability^)

    def register_capabilities(mut self, caps: CapabilitySet) raises:
        # Composition unions declarations: one global name is one capability,
        # no matter how many providers mention it. Strict duplicate rejection
        # lives in `register_capability` and `CapabilitySet.add`.
        for cap in caps.caps:
            var known = False
            for existing in self.declared_caps.caps:
                if existing.name == cap.name:
                    known = True
            if not known:
                self.declared_caps.add(cap.copy())

    def register_effect(mut self, tag: String) -> Int:
        for i in range(len(self.effect_names)):
            if self.effect_names[i] == tag:
                return i
        var id = len(self.effect_names)
        self.effect_names.append(tag.copy())
        return id

    def register_op(mut self, spec: OpSpec):
        var stamped = spec.copy()
        if stamped.provider.byte_length() == 0:
            stamped.provider = self.provider.copy()
        if stamped.version.byte_length() == 0:
            stamped.version = self.provider_version.copy()
        self.target_specs.append(stamped^)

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
        var frozen_caps = freeze_capabilities(
            self.declared_caps, self.allowed_caps
        )
        for entry in native_table.entries:
            for name in entry.caps:
                if not frozen_caps.has(name):
                    raise Error(
                        "capability: unknown '"
                        + name
                        + "' required by native '"
                        + entry.name
                        + "'"
                    )
        var op_entries = List[OpEntry]()
        for i in range(len(op_table)):
            op_entries.append(OpEntry(op_table[i].copy()))
        return FrozenRegistry(
            op_table.copy(),
            op_entries.copy(),
            native_table,
            op_fingerprint(op_table),
            native_fingerprint(native_table.entries, frozen_caps),
            effect_fingerprint(self.effect_names),
            frozen_caps,
            self.effect_names.copy(),
            self.symbol_sources.copy(),
        )
