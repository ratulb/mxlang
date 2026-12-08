# Snapshot round-trip: encode -> decode preserves observable machine state.
#
# Each case snapshots a real machine at a boundary (parked effect, fault,
# completion), restores it against a freshly built equivalent `Program`, and
# checks (a) re-encoding is a fixpoint and (b) resuming both machines reaches
# the same result/data/fault. Tampered identity must fail closed.
from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    Echo,
    EffectResult,
    Machine,
    MachineLimits,
    Program,
    Value,
    embedding_authoring_registry,
)
from mxlang.snapshot import decode_machine_snapshot, encode_machine_snapshot


struct Tally(Movable):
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

    def eq(mut self, name: String, got: String, want: String):
        if got == want:
            self.passed += 1
            print("  ok    " + name)
        else:
            self.failed += 1
            print("  FAIL  " + name + "  got='" + got + "' want='" + want + "'")


def program_of(units: List[String], natives: Bool) raises -> Program:
    var sources = List[XMLform]()
    for unit in units:
        sources.append(XMLform.parse(unit))
    var registry = embedding_authoring_registry()
    if natives:
        registry.register_native[Echo]()
    return Program(sources^, registry.freeze())


def machine_of(
    units: List[String],
    data_xml: String = "<data/>",
    natives: Bool = False,
    max_steps: Int = 100000,
) raises -> Machine:
    var program = program_of(units, natives)
    return Machine(program^, XMLform.parse(data_xml), limits=MachineLimits(fuel=max_steps))


def restore(
    mut t: Tally,
    name: String,
    machine: Machine,
    units: List[String],
    natives: Bool,
) raises -> Machine:
    var text = encode_machine_snapshot(machine).toString()
    var program = program_of(units, natives)
    var restored = decode_machine_snapshot(program^, XMLform.parse(text))
    var again = encode_machine_snapshot(restored).toString()
    t.check(name + " codec fixpoint", again == text)
    return restored^


def units_of(body: String, rules_xml: String = "") -> List[String]:
    var units = List[String]()
    units.append("<workflow name='test' version='1'>" + body + "</workflow>")
    if rules_xml.byte_length() > 0:
        units.append(rules_xml)
    return units^


def test_effect_round_trip(mut t: Tally) raises:
    print("effect boundary")
    var units = units_of(
        "<SET path='x'><NUM>10</NUM></SET>"
        "<INVOKE_STATIC name='Echo' into='r'><TEXT>&lt;p&gt;hi&lt;/p&gt;</TEXT></INVOKE_STATIC>"
        "<SET path='y'><GET path='r'/></SET>"
    )
    var m = machine_of(units, natives=True)
    m.run()
    t.check("effect parks", m.status == STATUS_EFFECT)
    t.check("effect has stack", len(m.stack) > 0)
    var restored = restore(t, "effect", m, units, natives=True)
    t.check("effect status", restored.status == m.status)
    t.check("effect steps", restored.steps == m.steps)
    t.check("effect stack depth", len(restored.stack) == len(m.stack))
    t.check("effect pending kind", restored.pending_effect.value().kind == m.pending_effect.value().kind)
    t.check(
        "effect pending payload",
        restored.pending_effect.value().payload.toString()
        == m.pending_effect.value().payload.toString(),
    )
    t.eq("effect data", restored.data().toString(), m.data().toString())
    var result = EffectResult.from_value(Value.from_text("done"))
    m.resume_effect(result.copy())
    restored.resume_effect(result.copy())
    t.check("effect both done", m.status == STATUS_DONE and restored.status == STATUS_DONE)
    t.eq("effect final data", restored.data().toString(), m.data().toString())
    t.eq("effect final output", restored.output_text(), m.output_text())


def test_recursive_scope_round_trip(mut t: Tally) raises:
    print("recursive scope boundary")
    var rules = (
        "<xrules><xrule name='countdown' params='n'>"
        "<IF><GT><GET path='n'/><NUM>0</NUM></GT>"
        "<THEN>"
        "<CALL rule='countdown' into='r'>"
        "<ARG name='n'><SUB><GET path='n'/><NUM>1</NUM></SUB></ARG>"
        "</CALL>"
        "<RETURN><ADD><GET path='r'/><NUM>1</NUM></ADD></RETURN>"
        "</THEN>"
        "<ELSE>"
        "<INVOKE_STATIC name='Echo' into='e'><TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>"
        "<RETURN><NUM>1</NUM></RETURN>"
        "</ELSE></IF></xrule></xrules>"
    )
    var units = units_of(
        "<CALL rule='countdown' into='z'><ARG name='n'><NUM>5</NUM></ARG></CALL>",
        rules,
    )
    var m = machine_of(units, natives=True)
    m.run()
    t.check("recursion parks", m.status == STATUS_EFFECT)
    t.check("recursion stack is deep", len(m.stack) >= 5)
    var restored = restore(t, "recursion", m, units, natives=True)
    t.check("recursion stack depth", len(restored.stack) == len(m.stack))
    t.check(
        "recursion scope handles",
        restored.ctx.scope == m.ctx.scope,
    )
    var result = EffectResult.from_value(Value.from_text("done"))
    m.resume_effect(result.copy())
    restored.resume_effect(result.copy())
    t.check(
        "recursion both done", m.status == STATUS_DONE and restored.status == STATUS_DONE
    )
    t.eq("recursion final data", restored.data().toString(), m.data().toString())


def test_faulted_round_trip(mut t: Tally) raises:
    print("faulted boundary")
    var units = units_of(
        "<SET path='a'><NUM>1</NUM></SET><SET path='b'><GET path='missing'/></SET>"
    )
    var m = machine_of(units)
    m.run()
    t.check("faulted", m.status == STATUS_FAULTED)
    var restored = restore(t, "faulted", m, units, natives=False)
    t.check("faulted status", restored.status == m.status)
    t.eq("faulted code", restored.fault.code, m.fault.code)
    t.eq("faulted subcode", restored.fault.subcode, m.fault.subcode)
    t.eq("faulted message", restored.fault.message, m.fault.message)
    t.eq("faulted data", restored.data().toString(), m.data().toString())


def test_done_round_trip(mut t: Tally) raises:
    print("done boundary")
    var units = units_of(
        "<SET path='x'><NUM>7</NUM></SET><RETURN><GET path='x'/></RETURN>"
    )
    var m = machine_of(units)
    m.run()
    t.check("done", m.status == STATUS_DONE)
    var restored = restore(t, "done", m, units, natives=False)
    t.check("done status", restored.status == m.status)
    t.check("done has result", restored.has_result())
    t.eq("done result", restored.result().canonical(), m.result().canonical())
    t.eq("done data", restored.data().toString(), m.data().toString())


def test_fail_closed(mut t: Tally) raises:
    print("fail closed")
    var units = units_of(
        "<INVOKE_STATIC name='Echo' into='r'><TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>"
    )
    var m = machine_of(units, natives=True)
    m.run()
    var text = encode_machine_snapshot(m).toString()

    var tampered = XMLform.parse(text)
    var identity = tampered.child(0)
    _ = identity.setAttribute("units_hash", "tampered")
    var rejected = False
    try:
        var program = program_of(units, False)
        _ = decode_machine_snapshot(program^, tampered)
    except e:
        _ = e
        rejected = True
    t.check("tampered content hash rejected", rejected)

    var bad_version = XMLform.parse(text)
    _ = bad_version.setAttribute("version", "999")
    var version_rejected = False
    try:
        var program = program_of(units, False)
        _ = decode_machine_snapshot(program^, bad_version)
    except e:
        _ = e
        version_rejected = True
    t.check("unknown version rejected", version_rejected)

    var bad_op = XMLform.parse(text)
    var stack = bad_op.child(0)
    for i in range(len(bad_op)):
        if String(bad_op.child(i).tag()) == "stack":
            stack = bad_op.child(i)
    _ = stack.child(0).setAttribute("op", "9999")
    var op_rejected = False
    try:
        var program = program_of(units, True)
        _ = decode_machine_snapshot(program^, bad_op)
    except e:
        _ = e
        op_rejected = True
    t.check("activation op mismatch rejected", op_rejected)


def main() raises:
    print("mxlang snapshot round-trip")
    var t = Tally()
    test_effect_round_trip(t)
    test_recursive_scope_round_trip(t)
    test_faulted_round_trip(t)
    test_done_round_trip(t)
    test_fail_closed(t)
    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("snapshot tests failed")
