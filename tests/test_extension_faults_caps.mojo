# M2: extension faults/subcodes/caps. Base codes are fixed; extensions own
# subcodes and capability bits; the kernel vocabulary is unchanged.
from mxtree import XMLform

from mxlang import (
    EFFECT_PART_VALUE,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    EffectPart,
    EffectResult,
    CapabilitySet,
    FrozenRegistry,
    Machine,
    Value,
    capability_policy,
    embedding_authoring_registry,
    freeze_capabilities,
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


def value_part(name: String, text: String) -> EffectPart:
    var part = EffectPart()
    part.name = name
    part.kind = EFFECT_PART_VALUE
    part.value = Value.from_text(text)
    return part^


def composed_registry(allowed: CapabilitySet) raises -> FrozenRegistry:
    var base = embedding_authoring_registry()
    var extensions = DbTags.registry()
    ActorTags.register(extensions)
    var merged = merge_registries(base, extensions)
    merged.allowed_caps = allowed.copy()
    return merged.freeze()


def try_get(catch_attrs: String) raises -> Machine:
    var source = (
        "<workflow name='faults' version='1'><TRY><BODY>"
        "<GET_DOCUMENT into='doc' missing='fault'>"
        "<DOC><TEXT>customer</TEXT></DOC>"
        "<KEY><TEXT>gone</TEXT></KEY>"
        "</GET_DOCUMENT>"
        "</BODY><CATCH "
        + catch_attrs
        + "><SET path='caught'><TEXT>yes</TEXT></SET></CATCH></TRY></workflow>"
    )
    return Machine(
        XMLform.parse(source),
        XMLform("data"),
        composed_registry(capability_policy("all")),
    )


def resume_not_found(mut m: Machine) raises:
    var parts = List[EffectPart]()
    parts.append(value_part("found", "false"))
    m.resume_effect(EffectResult.from_parts(parts^))


def main() raises:
    print("M2 extension faults/subcodes/caps")
    var t = Tally()

    var caught = try_get("code='native' subcode='missing'")
    caught.run()
    t.check("faulting tag parks first", caught.status == STATUS_EFFECT)
    resume_not_found(caught)
    t.check("matching subcode catches", caught.status == STATUS_DONE)
    t.check("catch body ran", caught.data().toString().find("caught") >= 0)

    var wrong = try_get("code='native' subcode='transient'")
    wrong.run()
    resume_not_found(wrong)
    t.check("wrong subcode does not catch", wrong.status == STATUS_FAULTED)
    t.check("uncaught fault keeps base", wrong.fault_code() == "native")
    t.check("uncaught fault keeps subcode", wrong.fault.subcode == "missing")

    var base_only = try_get("code='native'")
    base_only.run()
    resume_not_found(base_only)
    t.check("base-code catch ignores subcode", base_only.status == STATUS_DONE)

    var subcode_as_code_static = False
    try:
        _ = try_get("code='missing'")
    except e:
        subcode_as_code_static = String(e).find("uncatchable CATCH code") >= 0
    t.check("subcode is not a base code", subcode_as_code_static)

    var standard = standard_capabilities()
    t.check("kernel vocabulary has no db-read", not standard.has("db-read"))
    t.check("kernel vocabulary has no actor-send", not standard.has("actor-send"))
    var db_caps = db_capabilities()
    var actor_caps = actor_capabilities()
    t.check("db extension declares db-read", db_caps.has("db-read"))
    t.check("actor extension declares actor-send", actor_caps.has("actor-send"))
    t.check(
        "db extension does not declare actor-send",
        not db_caps.has("actor-send"),
    )
    t.check(
        "actor extension does not declare db-read",
        not actor_caps.has("db-read"),
    )
    var declared = standard_capabilities()
    for cap in db_caps.caps:
        declared.add(cap.copy())
    for cap in actor_caps.caps:
        declared.add(cap.copy())
    var frozen = freeze_capabilities(declared, capability_policy("all"))
    t.check(
        "extension mask parses by name",
        frozen.mask_for(db_capabilities().names()) == frozen.bit_for("db-read")
        | frozen.bit_for("db-write"),
    )
    t.check(
        "extension mask composes",
        frozen.mask_for_set(capability_policy("pure,actor-send"))
        == frozen.bit_for("pure") | frozen.bit_for("actor-send"),
    )

    var db_only = Machine(
        XMLform.parse(
            "<workflow name='p' version='1'>"
            "<GET_DOCUMENT into='doc'>"
            "<DOC><TEXT>customer</TEXT></DOC>"
            "<KEY><TEXT>c1</TEXT></KEY>"
            "</GET_DOCUMENT></workflow>"
        ),
        XMLform("data"),
        composed_registry(capability_policy("db-read")),
    )
    db_only.run()
    t.check("db cap granted runs db tag", db_only.status == STATUS_EFFECT)

    var actor_denied = Machine(
        XMLform.parse(
            "<workflow name='p' version='1'>"
            "<SEND to='ui'><TEXT>x</TEXT></SEND></workflow>"
        ),
        XMLform("data"),
        composed_registry(capability_policy("db-read")),
    )
    actor_denied.run()
    t.check("actor cap absent faults", actor_denied.status == STATUS_FAULTED)
    t.check("actor cap absent code", actor_denied.fault_code() == "denied")

    var actor_only = Machine(
        XMLform.parse(
            "<workflow name='p' version='1'>"
            "<SEND to='ui'><TEXT>x</TEXT></SEND></workflow>"
        ),
        XMLform("data"),
        composed_registry(capability_policy("actor-send")),
    )
    actor_only.run()
    t.check("actor cap granted runs message tag", actor_only.status == STATUS_EFFECT)

    var db_denied = Machine(
        XMLform.parse(
            "<workflow name='p' version='1'>"
            "<GET_DOCUMENT into='doc'>"
            "<DOC><TEXT>customer</TEXT></DOC>"
            "<KEY><TEXT>c1</TEXT></KEY>"
            "</GET_DOCUMENT></workflow>"
        ),
        XMLform("data"),
        composed_registry(capability_policy("actor-send")),
    )
    db_denied.run()
    t.check("db cap absent faults", db_denied.status == STATUS_FAULTED)
    t.check("db cap absent code", db_denied.fault_code() == "denied")

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_extension_faults_caps failed")
