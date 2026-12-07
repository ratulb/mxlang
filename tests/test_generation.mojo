# Generation/boundary swap: Program identity, CodeView install, fingerprints.
from mxtree import XMLform

from mxlang import (
    DIRECTIVE_PUSH,
    DIRECTIVE_YIELD,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_SUSPENDED,
    Activation,
    Directive,
    Echo,
    EffectResult,
    FsRead,
    Machine,
    OpSpec,
    Program,
    Registry,
    TagCtx,
    Unit,
    Value,
    get_path,
    op_fingerprint,
    target_authoring_registry,
    target_registry,
    x_text,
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


def path_text(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("")
    return x_text(found.value())


def machine_of(
    source: String,
    data_xml: String = "<data/>",
    generation: Int = 0,
    max_steps: Int = 100000,
) raises -> Machine:
    var sources = List[XMLform]()
    sources.append(XMLform.parse(source))
    var program = Program(sources^, target_registry(), generation=generation)
    return Machine(program^, XMLform.parse(data_xml), max_steps)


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


def ask_exec(mut ctx: TagCtx, mut act: Activation, node: XMLform) raises -> Directive:
    _ = act
    _ = node
    ctx.emit(0, XMLform("ask"))
    return Directive(DIRECTIVE_YIELD)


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

    var swap_source = program_of("<SEQ/>")
    var swap_bad = program_of("<SEQ/>", generation=1)
    swap_bad.frozen.native_fingerprint = String("0")
    var swap_machine = Machine(swap_source^, XMLform("data"))
    var swap_bad_rejected = False
    try:
        swap_machine.swap_program(swap_bad^)
    except e:
        swap_bad_rejected = String(e).find("fingerprint mismatch") >= 0
    t.check("swap fingerprint mismatch fails closed", swap_bad_rejected)
    t.check("failed swap keeps generation", swap_machine.generation == 0)

    var swapped = machine_of(
        "<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>",
        "<data><keep>7</keep></data>",
    )
    var next = two_unit_program(1)
    swapped.swap_program(next^)
    t.check("swap generation", swapped.generation == 1)
    swapped.run()
    t.check("swap ran new entry", path_text(swapped.data(), "b") == "2")
    t.check("swap kept seeded data", path_text(swapped.data(), "keep") == "7")
    t.check("swap skipped old entry", path_text(swapped.data(), "a") == "")

    var done = machine_of("<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>")
    done.run()
    t.check("first run completes", done.status == STATUS_DONE)
    var done_next = two_unit_program(1)
    done.swap_program(done_next^)
    t.check("swap keeps status", done.status == STATUS_DONE)
    t.check("swap keeps data", path_text(done.data(), "a") == "1")
    t.check("swap installs new entry", done.entry()[0] == 1)
    t.check("swap advances generation", done.generation == 1)

    var shared = machine_of("<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>")
    var old = shared.code_handle()
    var shared_next = two_unit_program(1)
    shared.swap_program(shared_next^)
    t.check("new handle sees new entry", shared.entry()[0] == 1)
    t.check("old handle stays usable", old.entry()[0] == 0)

    var ask_reg = target_authoring_registry()
    ask_reg.register_op(OpSpec("ASK", "", "", exec=ask_exec))
    _ = ask_reg.register_effect("ask")
    var ask_frozen = ask_reg.freeze()
    var parked = Machine(XMLform.parse("<SEQ><ASK/></SEQ>"), XMLform("data"), ask_frozen)
    parked.run()
    t.check("effect parks", parked.status == STATUS_EFFECT)
    var parked_rejected = False
    try:
        parked.swap_program(program_of("<SEQ/>", generation=1))
    except e:
        parked_rejected = String(e).find("pending effect") >= 0
    t.check("swap rejected with parked effect", parked_rejected)
    parked.generation += 1
    var gen_rejected = False
    try:
        parked.resume_effect(EffectResult.from_value(Value.from_text("x")))
    except e:
        gen_rejected = String(e).find("generation") >= 0
    t.check("resume rejects generation mismatch", gen_rejected)

    var busy = machine_of(
        "<SEQ><SET path=\"a\"><NUM>1</NUM></SET><SET path=\"b\"><NUM>2</NUM></SET></SEQ>",
        max_steps=1,
    )
    busy.run()
    t.check(
        "budget suspends with stack",
        busy.status == STATUS_SUSPENDED and len(busy.stack) > 0,
    )
    var stack_rejected = False
    try:
        busy.swap_program(program_of("<SEQ/>", generation=1))
    except e:
        stack_rejected = String(e).find("active activations") >= 0
    t.check("swap rejected with non-empty stack", stack_rejected)

    var push = machine_of("<SEQ/>")
    push.pending = Directive(DIRECTIVE_PUSH, 0)
    var push_rejected = False
    try:
        push.swap_program(program_of("<SEQ/>", generation=1))
    except e:
        push_rejected = String(e).find("PUSH") >= 0
    t.check("swap rejected with pending PUSH", push_rejected)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_generation failed")
