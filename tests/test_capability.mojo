# `mxlang::Capability`: the one capability vocabulary.
from mxlang import (
    CAP_ALL,
    CAP_PURE,
    CAP_READ,
    CAP_WRITE,
    Capability,
    CapabilitySet,
    caps_allows,
    parse_capability_mask,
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


def main() raises:
    print("mxlang Capability vocabulary")
    var t = Tally()
    var caps = standard_capabilities()

    t.eq("pure bit", caps.bit_for("pure"), CAP_PURE)
    t.eq("read bit", caps.bit_for("read"), CAP_READ)
    t.eq("write bit", caps.bit_for("write"), CAP_WRITE)
    t.check("has read", caps.has("read"))
    t.check("missing net name", not caps.has("nope"))

    t.eq("mask read+write", caps.mask_from_text("read,write"), CAP_READ | CAP_WRITE)
    t.eq("mask all", caps.mask_from_text("all"), CAP_ALL)
    t.eq("mask none", caps.mask_from_text("none"), 0)
    t.eq("mask empty", caps.mask_from_text(""), 0)
    t.eq("parse helper", parse_capability_mask("read"), CAP_READ)

    var unknown = False
    try:
        _ = caps.mask_from_text("teleport")
    except e:
        unknown = String(e).find("unknown capability") >= 0
    t.check("unknown capability raises", unknown)

    t.check("allows subset", caps.allows(CAP_READ))
    t.check("allows all", caps.allows(CAP_ALL))
    t.check("denies missing", not caps_allows(CAP_ALL, CAP_READ))
    t.check("allows exact", caps_allows(CAP_READ, CAP_READ | CAP_WRITE))

    var extended = standard_capabilities()
    extended.add(Capability("db-read", 64))
    t.eq("extension bit", extended.bit_for("db-read"), 64)
    t.eq(
        "extension mask",
        extended.mask_from_text("read,db-read"),
        CAP_READ | 64,
    )
    t.check("extension allows", extended.allows(64))
    t.check("extension narrows all", extended.mask_from_text("all") == CAP_ALL | 64)

    var names = caps.names()
    t.eq("name count", len(names), 6)

    if t.failed > 0:
        raise Error("capability tests failed")
