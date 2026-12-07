# Program identity, CodeView pinning, and fingerprints.
from mxtree import XMLform

from mxlang import (
    Echo,
    FsRead,
    Machine,
    OpSpec,
    Program,
    Registry,
    Unit,
    op_fingerprint,
    target_registry,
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


def program_of(source: String, generation: Int = 0) raises -> Program:
    var sources = List[XMLform]()
    sources.append(XMLform.parse(source))
    return Program(sources^, target_registry(), generation=generation)


def two_unit_program(generation: Int) raises -> Program:
    var sources = List[XMLform]()
    sources.append(XMLform.parse("<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>"))
    sources.append(
        XMLform.parse("<SEQ name=\"other\"><SET path=\"b\"><NUM>2</NUM></SET></SEQ>")
    )
    var program = Program(sources^, target_registry(), generation=generation)
    program.set_entry(1, program.units[1].tree.nodeId())
    return program^


def main() raises:
    print("mxlang generation boundary swap")
    var t = Tally()

    var u1 = Unit(XMLform.parse("<SEQ><SET path=\"x\"><NUM>1</NUM></SET></SEQ>"))
    var u2 = Unit(XMLform.parse("<SEQ><SET path=\"x\"><NUM>1</NUM></SET></SEQ>"))
    var u3 = Unit(XMLform.parse("<SEQ><SET path=\"x\"><NUM>2</NUM></SET></SEQ>"))
    t.check("unit content hash stable", u1.content_hash == u2.content_hash)
    t.check("unit content hash changes", u1.content_hash != u3.content_hash)

    var p1 = program_of("<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>")
    var p2 = program_of("<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>")
    t.check("program content hash stable", p1.content_hash == p2.content_hash)
    var p3 = program_of("<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>", generation=3)
    t.check("program generation carried", p3.generation == 3)
    t.check(
        "generation is not content",
        p1.content_hash == p3.content_hash and p1.generation != p3.generation,
    )

    var two = two_unit_program(0)
    var entry_one_hash = two.content_hash
    two.set_entry(0, two.units[0].tree.nodeId())
    t.check("program content hash tracks entry", two.content_hash != entry_one_hash)

    var specs_a = List[OpSpec]()
    specs_a.append(OpSpec("EQ", "", "E E", provider="p", version="1"))
    var specs_b = List[OpSpec]()
    specs_b.append(OpSpec("EQ", "", "E E", provider="p", version="2"))
    t.check(
        "op fingerprint covers provider version",
        op_fingerprint(specs_a) != op_fingerprint(specs_b),
    )

    var reg_a = Registry()
    reg_a.register_op(OpSpec("X"))
    reg_a.register_native[Echo]()
    var reg_b = Registry()
    reg_b.register_op(OpSpec("X"))
    reg_b.register_native[FsRead]()
    var frozen_a = reg_a.freeze()
    var frozen_b = reg_b.freeze()
    t.check(
        "same tags different natives detected",
        frozen_a.native_fingerprint != frozen_b.native_fingerprint,
    )

    var reg_e1 = Registry()
    _ = reg_e1.register_effect("a")
    var reg_e2 = Registry()
    _ = reg_e2.register_effect("a")
    _ = reg_e2.register_effect("b")
    t.check(
        "effect fingerprint covers names",
        reg_e1.freeze().effect_fingerprint != reg_e2.freeze().effect_fingerprint,
    )

    var bad = program_of("<SEQ/>")
    bad.frozen.op_fingerprint = String("0")
    var bad_rejected = False
    try:
        _ = Machine(bad^, XMLform("data"))
    except e:
        bad_rejected = String(e).find("fingerprint mismatch") >= 0
    t.check("op fingerprint mismatch fails closed", bad_rejected)


    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_generation failed")
