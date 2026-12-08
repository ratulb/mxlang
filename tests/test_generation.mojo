# Program identity, CodeView pinning, and fingerprints.
from mxtree import XMLform

from mxlang import (
    CodeHandle,
    Echo,
    EffectResult,
    FsRead,
    Machine,
    OpSpec,
    Program,
    Registry,
    STATUS_DONE,
    STATUS_EFFECT,
    Unit,
    get_path,
    op_fingerprint,
    standard_capabilities,
    target_authoring_registry,
    target_registry,
    x_attr,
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


def program_of(source: String, generation: Int = 0) raises -> Program:
    var sources = List[XMLform]()
    sources.append(XMLform.parse(source))
    return Program(sources^, target_registry(), generation=generation)


def path_text(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("")
    return x_text(found.value())


def detached_handle() raises -> CodeHandle:
    var program = program_of(
        "<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>", generation=9
    )
    var machine = Machine(program^, XMLform("data"))
    machine.run()
    return machine.code_handle()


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
    print("mxlang program pinning and fingerprints")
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
    reg_a.register_capabilities(standard_capabilities())
    reg_a.register_op(OpSpec("X"))
    reg_a.register_native[Echo]()
    var reg_b = Registry()
    reg_b.register_capabilities(standard_capabilities())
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

    var bad_native = program_of("<SEQ/>")
    bad_native.frozen.native_fingerprint = String("0")
    var native_rejected = False
    try:
        _ = Machine(bad_native^, XMLform("data"))
    except e:
        native_rejected = String(e).find("fingerprint mismatch") >= 0
    t.check("native fingerprint mismatch fails closed", native_rejected)

    var bad_effect = program_of("<SEQ/>")
    bad_effect.frozen.effect_fingerprint = String("0")
    var effect_rejected = False
    try:
        _ = Machine(bad_effect^, XMLform("data"))
    except e:
        effect_rejected = String(e).find("fingerprint mismatch") >= 0
    t.check("effect fingerprint mismatch fails closed", effect_rejected)

    var bad_hash = program_of("<SEQ/>")
    bad_hash.content_hash = String("0")
    var hash_rejected = False
    try:
        _ = Machine(bad_hash^, XMLform("data"))
    except e:
        hash_rejected = String(e).find("content hash mismatch") >= 0
    t.check("content hash mismatch fails closed", hash_rejected)

    # A Machine pins one CodeHandle: run never replaces code or generation.
    var pin_program = program_of(
        "<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>", generation=7
    )
    var pinned = Machine(pin_program^, XMLform("data"))
    var pinned_addr = pinned.code.ptr.ptr()
    var pinned_entry = pinned.entry()
    pinned.run()
    t.check("run keeps code identity", pinned.code.ptr.ptr() == pinned_addr)
    t.check("run keeps entry", pinned.entry() == pinned_entry)
    t.check("run keeps generation", pinned.generation == 7)
    t.check(
        "handle copy shares the program",
        pinned.code_handle().ptr.ptr() == pinned_addr,
    )

    # A parked effect resumes on the same pinned program.
    var effect_reg = target_authoring_registry()
    effect_reg.register_native[Echo]()
    var parked_sources = List[XMLform]()
    parked_sources.append(
        XMLform.parse("<INVOKE_STATIC name='Echo' into='e' from='payload'/>")
    )
    var parked_program = Program(
        parked_sources^, effect_reg.freeze(), generation=5
    )
    var parked = Machine(
        parked_program^,
        XMLform.parse("<data><payload><mode>fail</mode></payload></data>"),
    )
    var parked_addr = parked.code.ptr.ptr()
    var parked_entry = parked.entry()
    parked.run()
    t.check("effect parks", parked.status == STATUS_EFFECT)
    t.check("park keeps issuing code", parked.code.ptr.ptr() == parked_addr)
    t.check("park keeps entry", parked.entry() == parked_entry)
    t.check("park keeps generation", parked.generation == 5)
    t.check(
        "park payload names native",
        x_attr(parked.pending_effect.value().payload, "name", "") == "Echo",
    )
    parked.resume_effect(EffectResult.from_tree(XMLform.parse("<ok>yes</ok>")))
    t.check("resume completes", parked.status == STATUS_DONE)
    t.check("resume keeps code", parked.code.ptr.ptr() == parked_addr)
    t.check("resume keeps entry", parked.entry() == parked_entry)
    t.check("resume keeps generation", parked.generation == 5)
    t.check("resume wrote result", path_text(parked.data(), "e") == "yes")

    # Shared ownership: a handle outlives the machine that installed it.
    var detached = detached_handle()
    t.check("surviving handle keeps entry unit", detached.entry()[0] == 0)
    t.check("surviving handle keeps units", len(detached.ptr[].units) == 1)

    # Each machine pins its own program; there is no shared/global code.
    var prog_a = program_of("<SEQ><SET path=\"a\"><NUM>1</NUM></SET></SEQ>")
    var prog_b = program_of("<SEQ><SET path=\"b\"><NUM>2</NUM></SET></SEQ>")
    var machine_a = Machine(prog_a^, XMLform("data"))
    var machine_b = Machine(prog_b^, XMLform("data"))
    var addr_a = machine_a.code.ptr.ptr()
    var addr_b = machine_b.code.ptr.ptr()
    t.check("machines pin distinct programs", addr_a != addr_b)
    machine_a.run()
    machine_b.run()
    t.check("machine a keeps its program", machine_a.code.ptr.ptr() == addr_a)
    t.check("machine b keeps its program", machine_b.code.ptr.ptr() == addr_b)
    t.check("machine a ran its program", path_text(machine_a.data(), "a") == "1")
    t.check("machine b ran its program", path_text(machine_b.data(), "b") == "2")

    # A CodeHandle installs without re-verification, and reset reuses it.
    var counter = program_of(
        "<SEQ><SET path=\"n\"><ADD><GET path=\"n\" default=\"0\"/><NUM>1</NUM></ADD></SET></SEQ>",
        generation=11,
    )
    var original = Machine(counter^, XMLform("data"))
    original.run()
    var handle = original.code_handle()
    var reused = Machine(handle.copy(), XMLform("data"))
    var reused_addr = reused.code.ptr.ptr()
    reused.run()
    t.check("reused handle keeps entry", reused.entry() == original.entry())
    t.check("reused handle keeps generation", reused.generation == 11)
    t.check("reused handle runs", path_text(reused.data(), "n") == "1")
    reused.reset()
    t.check("reset keeps code identity", reused.code.ptr.ptr() == reused_addr)
    t.check("reset clears steps", reused.steps == 0)
    t.check("reset clears result", not reused.has_result())
    t.check("reset keeps data", path_text(reused.data(), "n") == "1")
    reused.run()
    t.check("reset reruns program", path_text(reused.data(), "n") == "2")

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_generation failed")
