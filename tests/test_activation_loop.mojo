# `mxlang::ActivationMachine`: v1 target activation-loop proof.
from mxtree import XMLform

from mxlang import (
    DIRECTIVE_DONE,
    DIRECTIVE_PASS,
    DIRECTIVE_RAISE,
    DIRECTIVE_YIELD,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_SUSPENDED,
    UNWIND_FAULT,
    Activation,
    ActivationMachine,
    Directive,
    EffectResult,
    OpSpec,
    Registry,
    TagCtx,
    Value,
    get_path,
    target_registry,
    target_seq_exec,
    target_seq_resume,
    target_set_exec,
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


def path_text(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("")
    return x_text(found.value())


# Custom ops for the unwind proof: a leaf that raises a fault, and a SEQ that
# handles that fault by finishing (the kernel then pops it).
def raise_fault_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_RAISE, UNWIND_FAULT)


def ask_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var payload = XMLform("ask")
    _ = payload.setText(x_attr(node, "q", ""))
    ctx.emit(0, payload)
    return Directive(DIRECTIVE_YIELD)


def ask_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var result = ctx.result()
    var box = XMLform("v")
    _ = box.setText(result.canonical())
    ctx.write(x_attr(node, "to", ""), box)
    return Directive(DIRECTIVE_DONE)


def handle_fault_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    if kind == UNWIND_FAULT:
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PASS)


def main() raises:
    print("mxlang ActivationMachine v1 target activation loop")
    var t = Tally()

    # 1. Root SEQ of leaves: exec/enter for SEQ, inline exec for SET leaves.
    var m1 = ActivationMachine(
        XMLform.parse(
            "<SEQ>"
            "<SET to=\"x\"><TEXT>hello</TEXT></SET>"
            "<SET to=\"y\"><NUM>41</NUM></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m1.run()
    var d1 = m1.data()
    t.check("seq root runs to DONE", m1.status == STATUS_DONE)
    t.check("first SET wrote text", path_text(d1, "x") == "hello")
    t.check("second SET wrote int", path_text(d1, "y") == "41")

    # 2. Nested SEQ: resume keeps each activation's cursor.
    var m2 = ActivationMachine(
        XMLform.parse(
            "<SEQ>"
            "<SET to=\"a\"><NUM>1</NUM></SET>"
            "<SEQ><SET to=\"b\"><NUM>2</NUM></SET></SEQ>"
            "<SET to=\"c\"><NUM>3</NUM></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m2.run()
    var d2 = m2.data()
    t.check("nested seq DONE", m2.status == STATUS_DONE)
    t.check("nested a", path_text(d2, "a") == "1")
    t.check("nested b", path_text(d2, "b") == "2")
    t.check("nested c", path_text(d2, "c") == "3")

    # 3. HALT stops the run before the following statement.
    var m3 = ActivationMachine(
        XMLform.parse(
            "<SEQ>"
            "<SET to=\"a\"><NUM>1</NUM></SET>"
            "<HALT/>"
            "<SET to=\"b\"><NUM>2</NUM></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m3.run()
    var d3 = m3.data()
    t.check("halt ends DONE", m3.status == STATUS_DONE)
    t.check("halt ran earlier SET", path_text(d3, "a") == "1")
    t.check("halt skipped later SET", path_text(d3, "b") == "")

    # 4. Root leaf: no activation pushed; inline DONE.
    var m4 = ActivationMachine(
        XMLform.parse("<SET to=\"only\"><TEXT>z</TEXT></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m4.run()
    var d4 = m4.data()
    t.check("root leaf DONE", m4.status == STATUS_DONE)
    t.check("root leaf wrote", path_text(d4, "only") == "z")

    # 5. Empty SEQ: enter returns DONE.
    var m5 = ActivationMachine(
        XMLform.parse("<SEQ/>"),
        XMLform("data"),
        target_registry(),
    )
    m5.run()
    t.check("empty seq DONE", m5.status == STATUS_DONE)

    # 6. Unwind handled by an enclosing activation.
    var reg_handled = Registry()
    reg_handled.register_op(
        OpSpec(
            "SEQ",
            "",
            "BODY*",
            exec=target_seq_exec,
            enter=target_seq_resume,
            resume=target_seq_resume,
            unwind=handle_fault_unwind,
        )
    )
    reg_handled.register_op(OpSpec("RAISE_FAULT", "", "", exec=raise_fault_exec))
    var m6 = ActivationMachine(
        XMLform.parse("<SEQ><RAISE_FAULT/></SEQ>"),
        XMLform("data"),
        reg_handled.freeze(),
    )
    m6.run()
    t.check("handled unwind DONE", m6.status == STATUS_DONE)

    # 7. Uncaught unwind faults.
    var reg_open = Registry()
    reg_open.register_op(
        OpSpec(
            "SEQ",
            "",
            "BODY*",
            exec=target_seq_exec,
            enter=target_seq_resume,
            resume=target_seq_resume,
        )
    )
    reg_open.register_op(OpSpec("RAISE_FAULT", "", "", exec=raise_fault_exec))
    var m7 = ActivationMachine(
        XMLform.parse("<SEQ><RAISE_FAULT/></SEQ>"),
        XMLform("data"),
        reg_open.freeze(),
    )
    m7.run()
    t.check("uncaught unwind FAULTED", m7.status == STATUS_FAULTED)
    t.check("uncaught unwind code", m7.fault_code() == "unwind")

    # 8. Fuel exhaustion suspends.
    var m8 = ActivationMachine(
        XMLform.parse(
            "<SEQ>"
            "<SET to=\"a\"><NUM>1</NUM></SET>"
            "<SET to=\"b\"><NUM>2</NUM></SET>"
            "<SET to=\"c\"><NUM>3</NUM></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
        max_steps=1,
    )
    m8.run()
    t.check("budget suspends", m8.status == STATUS_SUSPENDED)
    t.check("budget code", m8.fault_code() == "budget")

    # 9. Effect parking: YIELD emits a slim effect and resume places the result.
    var reg_effect = Registry()
    reg_effect.register_op(
        OpSpec(
            "SEQ",
            "",
            "BODY*",
            exec=target_seq_exec,
            enter=target_seq_resume,
            resume=target_seq_resume,
        )
    )
    reg_effect.register_op(OpSpec("SET", "to", "EXPR", exec=target_set_exec))
    reg_effect.register_op(
        OpSpec(
            "ASK",
            "to,q",
            "",
            exec=ask_exec,
            resume=ask_resume,
        )
    )
    _ = reg_effect.register_effect("ask")
    var frozen_effect = reg_effect.freeze()
    t.check("dense effect id", frozen_effect.effect_id("ask") == 0)
    t.check("unknown effect id", frozen_effect.effect_id("nope") == -1)

    var m9 = ActivationMachine(
        XMLform.parse(
            "<SEQ>"
            "<ASK to=\"a\" q=\"one\"/>"
            "<ASK to=\"b\" q=\"two\"/>"
            "</SEQ>"
        ),
        XMLform("data"),
        frozen_effect,
    )
    m9.run()
    t.check("effect parks", m9.status == STATUS_EFFECT)
    t.check("effect kind", m9.pending_effect.value().kind == 0)
    t.check("effect seq first", m9.pending_effect.value().seq == 0)
    t.check(
        "effect payload first",
        x_text(m9.pending_effect.value().payload) == "one",
    )

    m9.resume_effect(EffectResult.from_value(Value.from_text("A")))
    t.check("first effect resumed", path_text(m9.data(), "a") == "A")
    t.check("second effect parks", m9.status == STATUS_EFFECT)
    t.check("effect seq second", m9.pending_effect.value().seq == 1)
    t.check(
        "effect payload second",
        x_text(m9.pending_effect.value().payload) == "two",
    )

    m9.resume_effect(EffectResult.from_value(Value.from_text("B")))
    t.check("effect run DONE", m9.status == STATUS_DONE)
    t.check("second effect resumed", path_text(m9.data(), "b") == "B")

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_activation_loop failed")
