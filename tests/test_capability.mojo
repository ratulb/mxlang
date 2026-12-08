# `mxlang::Capability`: named capabilities, bits only at freeze.
from mxlang import (
    Capability,
    CapabilitySet,
    all_capabilities,
    capabilities_allow,
    capability_policy,
    freeze_capabilities,
    standard_capabilities,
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

    def eq(mut self, name: String, got: Int, want: Int):
        self.check(name + " got=" + String(got) + " want=" + String(want), got == want)


def _names2(a: String, b: String) -> List[String]:
    var out = List[String]()
    out.append(a)
    out.append(b)
    return out^


def main() raises:
    print("mxlang Capability vocabulary")
    var t = Tally()
    var caps = standard_capabilities()

    t.check("standard names", len(caps) == 6 and caps.has("read") and caps.has("ipc"))
    t.check("missing name", not caps.has("nope"))

    var policy = capability_policy("read,write")
    t.check("policy names", policy.has("read") and policy.has("write"))
    t.check("policy excludes", not policy.has("net"))
    t.check("policy none", len(capability_policy("none")) == 0)
    t.check("policy all", capability_policy("all").is_all())

    var frozen = freeze_capabilities(caps, policy)
    t.eq("sorted dense bits", len(frozen), 6)
    t.eq("pure is dense bit 3", frozen.bit_for("pure"), 8)
    t.eq("read is dense bit 4", frozen.bit_for("read"), 16)
    t.eq(
        "policy mask",
        frozen.allowed,
        frozen.bit_for("read") | frozen.bit_for("write"),
    )
    t.check("allows granted", frozen.allows_name("read"))
    t.check("denies ungranted", not frozen.allows_name("net"))
    t.check(
        "allows names subset",
        frozen.allows_names(_names2("read", "write")),
    )
    t.check(
        "denies names superset",
        not frozen.allows_names(_names2("read", "net")),
    )

    var all_frozen = freeze_capabilities(caps, all_capabilities())
    t.eq("all policy covers every declared bit", all_frozen.allowed, all_frozen.all_bits())
    t.eq("all policy mask", frozen.mask_for_set(all_capabilities()), all_frozen.all_bits())

    var unknown = False
    try:
        _ = freeze_capabilities(caps, capability_policy("teleport"))
    except e:
        unknown = String(e).find("unknown 'teleport'") >= 0
    t.check("unknown policy name fails closed", unknown)

    var extended = standard_capabilities()
    extended.add(Capability("db-read"))
    var extended_frozen = freeze_capabilities(extended, all_capabilities())
    t.eq("extension gets a dense bit", extended_frozen.bit_for("db-read"), 1)
    t.eq("extension shifts later bits", extended_frozen.bit_for("exec"), 2)
    t.check(
        "extension has no fixed bit",
        extended_frozen.bit_for("db-read") != frozen.bit_for("pure"),
    )

    # Same names, different declaration order -> identical assignment.
    var reversed = CapabilitySet()
    reversed.add(Capability("write"))
    reversed.add(Capability("net"))
    reversed.add(Capability("read"))
    reversed.add(Capability("ipc"))
    reversed.add(Capability("exec"))
    reversed.add(Capability("pure"))
    var reversed_frozen = freeze_capabilities(reversed, policy)
    var same = True
    for name in caps.names():
        if reversed_frozen.bit_for(name) != frozen.bit_for(name):
            same = False
    t.check("assignment depends only on sorted names", same)
    t.eq("policy mask is order independent", reversed_frozen.allowed, frozen.allowed)

    t.check(
        "policy containment",
        capabilities_allow(_names2("read", "read"), policy),
    )
    t.check(
        "policy denial",
        not capabilities_allow(_names2("read", "net"), policy),
    )
    t.check(
        "all policy allows any declared name",
        capabilities_allow(_names2("db-read", "db-read"), all_capabilities()),
    )

    if t.failed > 0:
        raise Error("capability tests failed")
