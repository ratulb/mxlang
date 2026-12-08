# M2: registry merge/freeze across independent extension registries.
from mxtree import XMLform

from mxlang import (
    Capability,
    CapabilitySet,
    Echo,
    Invokable,
    InvokableTable,
    NativeCtx,
    OpSpec,
    Registry,
    Symbol,
    Unit,
    all_capabilities,
    capability_policy,
    freeze_capabilities,
    native_spec,
    standard_capabilities,
)
from mxlang.composition import merge_registries
from mxlang.extensions import (
    ActorTags,
    DbTags,
    actor_capabilities,
    db_capabilities,
)


struct Tally:
    var passed: Int
    var failed: Int

    def __init__(out self):
        self.passed = 0
        self.failed = 0

    def check(mut self, name: String, cond: Bool):
        if cond:
            self.passed += 1
            print("  ok    " + name)
        else:
            self.failed += 1
            print("  FAIL  " + name)


struct Ping(Invokable):
    comptime NAME: StaticString = "Ping"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = False

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        _ = output.setText(input.text())


def _no_symbols(unit: Unit, unit_idx: Int) raises -> List[Symbol]:
    _ = unit
    _ = unit_idx
    return List[Symbol]()


def _registry_a() raises -> Registry:
    var reg = Registry()
    reg.set_provider("a", "1")
    reg.register_capabilities(standard_capabilities())
    reg.register_op(OpSpec("ALPHA", "", ""))
    reg.register_native[Ping]()
    _ = reg.register_effect("alpha")
    reg.register_symbol_source(_no_symbols)
    return reg^


def _registry_with_op(name: String) raises -> Registry:
    var reg = Registry()
    reg.set_provider(name, "1")
    reg.register_op(OpSpec(name, "", ""))
    return reg^


def _registry_with_ping(mut reg: Registry):
    reg.register_native[Ping]()


def _registry_b() raises -> Registry:
    var reg = Registry()
    reg.set_provider("b", "1")
    reg.register_capabilities(standard_capabilities())
    reg.register_op(OpSpec("BETA", "", ""))
    reg.register_native[Echo]()
    _ = reg.register_effect("beta")
    reg.register_symbol_source(_no_symbols)
    return reg^


def main() raises:
    print("M2 registry merge/freeze")
    var t = Tally()

    var a = _registry_a()
    var b = _registry_b()
    var merged = merge_registries(a, b)
    var frozen = merged.freeze()
    t.check("merged alpha op", frozen.op_id("ALPHA") == 0)
    t.check("merged beta op", frozen.op_id("BETA") == 1)
    t.check("merged alpha effect", frozen.effect_id("alpha") == 0)
    t.check("merged beta effect", frozen.effect_id("beta") == 1)
    t.check("merged native Ping", frozen.native_table.bind("Ping") == 0)
    t.check("merged native Echo", frozen.native_table.bind("Echo") == 1)
    t.check("merged symbol sources", len(frozen.symbol_sources) == 2)

    var reverse = merge_registries(_registry_b(), _registry_a()).freeze()
    t.check(
        "op ids canonical regardless of merge order",
        reverse.op_id("ALPHA") == frozen.op_id("ALPHA")
        and reverse.op_id("BETA") == frozen.op_id("BETA"),
    )
    t.check(
        "op fingerprint canonical regardless of merge order",
        reverse.op_fingerprint == frozen.op_fingerprint,
    )
    t.check(
        "native fingerprint follows merge order",
        reverse.native_fingerprint != frozen.native_fingerprint,
    )
    t.check(
        "native ids follow merge order",
        reverse.native_table.bind("Echo") == 0
        and reverse.native_table.bind("Ping") == 1,
    )

    var frozen_a = a.freeze()
    var frozen_b = b.freeze()
    t.check("merge does not mutate base", frozen_a.op_id("BETA") == -1)
    t.check("merge does not mutate extra", frozen_b.op_id("ALPHA") == -1)
    t.check("merge does not mutate base effects", frozen_a.effect_id("beta") == -1)
    t.check(
        "independent freezes are stable",
        a.freeze().op_fingerprint == frozen_a.op_fingerprint,
    )
    t.check(
        "capability assignment is deterministic across registries",
        frozen_a.allowed_caps.bit_for("read")
        == frozen_b.allowed_caps.bit_for("read")
        and frozen.allowed_caps.bit_for("read") == frozen_a.allowed_caps.bit_for("read"),
    )

    var dup_tag = merge_registries(_registry_a(), _registry_a())
    var duplicate_tag = False
    try:
        _ = dup_tag.freeze()
    except e:
        duplicate_tag = String(e).find("duplicate mxlang::OpSpec tag 'ALPHA'") >= 0
    t.check("duplicate op tag rejected at freeze", duplicate_tag)

    var side_one = _registry_with_op("ONE")
    _registry_with_ping(side_one)
    var side_two = _registry_with_op("TWO")
    _registry_with_ping(side_two)
    var dup_native = merge_registries(side_one, side_two)
    var duplicate_native = False
    try:
        _ = dup_native.freeze()
    except e:
        duplicate_native = String(e).find("duplicate native name 'Ping'") >= 0
    t.check("duplicate native name rejected at freeze", duplicate_native)

    var left = Registry(InvokableTable(native_spec[Ping]()), all_capabilities())
    var right = Registry(InvokableTable(native_spec[Ping]()), all_capabilities())
    var duplicate_invokable = False
    try:
        _ = merge_registries(left, right)
    except e:
        duplicate_invokable = String(e).find("duplicate native name 'Ping'") >= 0
    t.check("duplicate native rejected while merging", duplicate_invokable)

    var narrow = Registry()
    narrow.register_capabilities(standard_capabilities())
    narrow.allowed_caps = capability_policy("read,write")
    var narrower = Registry()
    narrower.allowed_caps = capability_policy("read")
    var policy = merge_registries(narrow, narrower)
    t.check(
        "merged policy is least privilege",
        policy.allowed_caps.has("read") and not policy.allowed_caps.has("write"),
    )
    var policy_frozen = policy.freeze()
    t.check(
        "merged policy survives freeze",
        policy_frozen.allowed_caps.allowed
        == policy_frozen.allowed_caps.bit_for("read"),
    )
    t.check("default policy is all", Registry().allowed_caps.is_all())

    var duplicate_decl = Registry()
    duplicate_decl.register_capability(Capability("read"))
    var duplicate_cap = False
    try:
        duplicate_decl.register_capability(Capability("read"))
    except e:
        duplicate_cap = String(e).find("duplicate 'read'") >= 0
    t.check("duplicate capability declaration rejected", duplicate_cap)

    var unknown_reg = Registry()
    var unknown_native = False
    try:
        unknown_reg.register_native[Ping]()
        _ = unknown_reg.freeze()
    except e:
        unknown_native = String(e).find("unknown 'pure'") >= 0
    t.check("unknown native capability fails closed", unknown_native)

    var extensions = merge_registries(DbTags.registry(), ActorTags.registry())
    var frozen_ext = extensions.freeze()
    t.check("db tag merged", frozen_ext.op_id("GET_DOCUMENT") >= 0)
    t.check("actor tag merged", frozen_ext.op_id("SEND") >= 0)
    t.check("db effect merged", frozen_ext.effect_id("db") >= 0)
    t.check("message effect merged", frozen_ext.effect_id("message") >= 0)
    t.check(
        "extension merge extends the standard fingerprint",
        frozen_ext.op_fingerprint != DbTags.registry().freeze().op_fingerprint,
    )

    var declared = standard_capabilities()
    for cap in db_capabilities().caps:
        declared.add(cap.copy())
    for cap in actor_capabilities().caps:
        declared.add(cap.copy())
    var assignment = freeze_capabilities(declared, all_capabilities())
    t.check(
        "db-read declared by db extension",
        assignment.has("db-read") and assignment.bit_for("db-read") > 0,
    )
    t.check(
        "actor-send declared by actor extension",
        assignment.has("actor-send") and assignment.bit_for("actor-send") > 0,
    )
    t.check(
        "extension names get distinct bits",
        assignment.bit_for("db-read") != assignment.bit_for("actor-send"),
    )
    t.check(
        "extension caps parse by name",
        assignment.mask_for(db_capabilities().names())
        == (assignment.bit_for("db-read") | assignment.bit_for("db-write")),
    )
    t.check(
        "standard vocabulary has no kernel cap additions",
        not db_capabilities().has("actor-send")
        and not actor_capabilities().has("db-read"),
    )

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_extension_registry failed")
