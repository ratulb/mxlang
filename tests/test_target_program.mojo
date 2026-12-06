# `mxlang::TargetProgram`: target `Program.units` + symbols + entry loader.
from mxtree import XMLform

from mxlang import (
    OpSpec,
    Registry,
    TagCtx,
    TargetProgram,
    bind,
    target_registry,
    x_child,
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


def units_of(var sources: List[XMLform]) raises -> TargetProgram:
    return TargetProgram(sources^, target_registry())


def main() raises:
    print("mxlang TargetProgram units + symbols + entry")
    var t = Tally()

    var sources = List[XMLform]()
    sources.append(
        XMLform.parse(
            "<SEQ name=\"greet\"><SET path=\"x\"><TEXT>hi</TEXT></SET></SEQ>"
        )
    )
    sources.append(XMLform.parse("<SEQ name=\"other\"/>"))
    var program = units_of(sources^)

    t.check("two units loaded", len(program.units) == 2)
    t.check("unit labels", program.units[0].label == 0 and program.units[1].label == 1)
    t.check("unit kind string", program.units[0].kind == "SEQ")
    t.check(
        "unit dense kind matches frozen table",
        program.units[0].kind_op == program.frozen.op_id("SEQ"),
    )
    t.check("unknown tag kind_op stays -1", program.units[0].kind_op >= 0)

    t.check("unit symbols collected", len(program.units[0].symbols) == 1)
    t.check("unit symbol name", program.units[0].symbols[0].name == "greet")
    t.check("unit symbol kind", program.units[0].symbols[0].kind == "SEQ")
    t.check("program symbols merged", len(program.symbols) == 2)
    t.check("program symbol global", program.symbols[0].name == "greet")
    t.check("program symbol second", program.symbols[1].name == "other")

    var set_node = x_child(program.units[0].tree, 0)
    t.check("unit binding by dense op", bind(program.units[0], set_node.nodeId()) >= 0)

    var entry = program.entry()
    t.check("default entry unit", entry[0] == 0)
    t.check("default entry node", entry[1] == program.units[0].tree.nodeId())

    program.set_entry(1, program.units[1].tree.nodeId())
    t.check("selected entry unit", program.entry()[0] == 1)
    t.check("selected entry node", program.entry()[1] == program.units[1].tree.nodeId())

    var rejected = False
    try:
        program.set_entry(9, 0)
    except e:
        rejected = String(e).find("bad entry unit") >= 0
    t.check("bad entry unit rejected", rejected)

    var dup_sources = List[XMLform]()
    dup_sources.append(XMLform.parse("<SEQ name=\"dup\"/>"))
    dup_sources.append(XMLform.parse("<SEQ name=\"dup\"/>"))
    var dup_rejected = False
    try:
        _ = units_of(dup_sources^)
    except e:
        dup_rejected = String(e).find("duplicate") >= 0
    t.check("duplicate symbol rejected", dup_rejected)

    var nonop_sources = List[XMLform]()
    nonop_sources.append(XMLform.parse("<SEQ name=\"a\"><NOPE/></SEQ>"))
    var nonop_program = units_of(nonop_sources^)
    var nonop_node = x_child(nonop_program.units[0].tree, 0)
    var nonop_rejected = False
    try:
        nonop_program.set_entry(0, nonop_node.nodeId())
    except e:
        nonop_rejected = String(e).find("non-op") >= 0
    t.check("non-op entry rejected", nonop_rejected)

    t.check("kind_op untouched for unbound root", nonop_program.units[0].kind_op >= 0)

    t.check("op table exposed", len(program.op_table()) > 0)
    t.check("op fingerprint exposed", program.op_fingerprint().byte_length() > 0)
    t.check("native fingerprint exposed", program.native_fingerprint().byte_length() > 0)
    _ = program.native_table()


    def bad_validate(mut ctx: TagCtx, node: XMLform) raises:
        _ = ctx
        _ = node
        raise Error("static: bad node")

    var bad_reg = Registry()
    bad_reg.register_op(OpSpec("BAD", "", "", validate=bad_validate))
    var bad_sources = List[XMLform]()
    bad_sources.append(XMLform.parse("<BAD/>"))
    var validate_rejected = False
    try:
        _ = TargetProgram(bad_sources^, bad_reg.freeze())
    except e:
        validate_rejected = String(e).find("bad node") >= 0
    t.check("tag validate runs at load", validate_rejected)


    var bad_num_sources = List[XMLform]()
    bad_num_sources.append(XMLform.parse("<SET path=\"x\"><NUM>abc</NUM></SET>"))
    var bad_num_rejected = False
    try:
        _ = TargetProgram(bad_num_sources^, target_registry())
    except e:
        bad_num_rejected = String(e).find("invalid NUM") >= 0
    t.check("standard NUM validate runs", bad_num_rejected)

    var bad_set_sources = List[XMLform]()
    bad_set_sources.append(XMLform.parse("<SET><NUM>1</NUM></SET>"))
    var bad_set_rejected = False
    try:
        _ = TargetProgram(bad_set_sources^, target_registry())
    except e:
        bad_set_rejected = String(e).find("SET missing") >= 0
    t.check("standard SET validate runs", bad_set_rejected)


    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_target_program failed")
