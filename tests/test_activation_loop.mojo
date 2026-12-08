# `mxlang::Machine`: v1 target activation-loop proof.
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
    Machine,
    MachineLimits,
    Directive,
    EffectResult,
    OpSpec,
    Registry,
    TagCtx,
    Program,
    Value,
    get_path,
    target_authoring_registry,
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
    print("mxlang Machine v1 target activation loop")
    var t = Tally()

    # 1. Root SEQ of leaves: exec/enter for SEQ, inline exec for SET leaves.
    var m1 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"x\"><TEXT>hello</TEXT></SET>"
            "<SET path=\"y\"><NUM>41</NUM></SET>"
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
    var m2 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"a\"><NUM>1</NUM></SET>"
            "<SEQ><SET path=\"b\"><NUM>2</NUM></SET></SEQ>"
            "<SET path=\"c\"><NUM>3</NUM></SET>"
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
    var m3 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"a\"><NUM>1</NUM></SET>"
            "<HALT/>"
            "<SET path=\"b\"><NUM>2</NUM></SET>"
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
    var m4 = Machine(
        XMLform.parse("<SET path=\"only\"><TEXT>z</TEXT></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m4.run()
    var d4 = m4.data()
    t.check("root leaf DONE", m4.status == STATUS_DONE)
    t.check("root leaf wrote", path_text(d4, "only") == "z")

    # 5. Empty SEQ: enter returns DONE.
    var m5 = Machine(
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
    var m6 = Machine(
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
    var m7 = Machine(
        XMLform.parse("<SEQ><RAISE_FAULT/></SEQ>"),
        XMLform("data"),
        reg_open.freeze(),
    )
    m7.run()
    t.check("uncaught unwind FAULTED", m7.status == STATUS_FAULTED)
    t.check("uncaught unwind code", m7.fault_code() == "unwind")

    # 8. Fuel exhaustion suspends.
    var m8 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"a\"><NUM>1</NUM></SET>"
            "<SET path=\"b\"><NUM>2</NUM></SET>"
            "<SET path=\"c\"><NUM>3</NUM></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
        limits=MachineLimits(fuel=1),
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

    var m9 = Machine(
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

    var reg_retry = target_authoring_registry()
    reg_retry.register_op(
        OpSpec("ASK", "to,q", "", exec=ask_exec, resume=ask_resume)
    )
    _ = reg_retry.register_effect("ask")
    var frozen_retry = reg_retry.freeze()
    var retry = Machine(
        XMLform.parse(
            "<SEQ><TRY><BODY><ASK to='a' q='one'/></BODY>"
            "<CATCH code='native' subcode='transient'>"
            "<ASK to='b' q='two'/></CATCH></TRY></SEQ>"
        ),
        XMLform("data"),
        frozen_retry,
    )
    retry.run()
    t.check("retry first attempt parks", retry.status == STATUS_EFFECT)
    retry.resume_fault("native", "transient: db busy")
    t.check("retry catch runs second attempt", retry.status == STATUS_EFFECT)
    t.check(
        "retry second payload",
        x_text(retry.pending_effect.value().payload) == "two",
    )
    retry.resume_effect(EffectResult.from_value(Value.from_text("B")))
    t.check("retry succeeds", retry.status == STATUS_DONE)
    t.check("retry result", path_text(retry.data(), "b") == "B")
    t.check("unwind stack empty after run", retry.unwinds.len() == 0)

    var m10 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"e\"><EQ><NUM>2</NUM><NUM>2.0</NUM></EQ></SET>"
            "<SET path=\"f\"><EQ><TEXT>a</TEXT><TEXT>b</TEXT></EQ></SET>"
            "<SET path=\"g\"><EQ>"
            "<EQ><NUM>1</NUM><NUM>1</NUM></EQ>"
            "<EQ><NUM>1</NUM><NUM>1</NUM></EQ>"
            "</EQ></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m10.run()
    t.check("eval dispatch runs", m10.status == STATUS_DONE)
    t.check("eq numeric true", path_text(m10.data(), "e") == "true")
    t.check("eq text false", path_text(m10.data(), "f") == "false")
    t.check("eq nested bool true", path_text(m10.data(), "g") == "true")

    var m11 = Machine(
        XMLform.parse("<SET path=\"x\"><NOPE/></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m11.run()
    t.check("unknown eval tag faults", m11.status == STATUS_FAULTED)
    t.check("unknown eval tag code", m11.fault_code() == "fault")


    var m12 = Machine(
        XMLform.parse(
            "<IF>"
            "<EQ><NUM>1</NUM><NUM>1</NUM></EQ>"
            "<THEN><SET path=\"t\"><TEXT>yes</TEXT></SET></THEN>"
            "<ELSE><SET path=\"e\"><TEXT>no</TEXT></SET></ELSE>"
            "</IF>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m12.run()
    t.check("if true runs THEN", m12.status == STATUS_DONE)
    t.check("if true wrote t", path_text(m12.data(), "t") == "yes")
    t.check("if true skipped ELSE", path_text(m12.data(), "e") == "")

    var m13 = Machine(
        XMLform.parse(
            "<IF>"
            "<EQ><TEXT>a</TEXT><TEXT>b</TEXT></EQ>"
            "<THEN><SET path=\"t\"><TEXT>yes</TEXT></SET></THEN>"
            "<ELSE><SET path=\"e\"><TEXT>no</TEXT></SET></ELSE>"
            "</IF>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m13.run()
    t.check("if false runs ELSE", m13.status == STATUS_DONE)
    t.check("if false wrote e", path_text(m13.data(), "e") == "no")
    t.check("if false skipped THEN", path_text(m13.data(), "t") == "")

    var m14 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<IF><EQ><NUM>0</NUM><NUM>1</NUM></EQ>"
            "<THEN><SET path=\"x\"><TEXT>bad</TEXT></SET></THEN>"
            "</IF>"
            "<SET path=\"after\"><TEXT>ok</TEXT></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m14.run()
    t.check("if without ELSE continues", m14.status == STATUS_DONE)
    t.check("if without ELSE skipped THEN", path_text(m14.data(), "x") == "")
    t.check("if without ELSE ran after", path_text(m14.data(), "after") == "ok")


    var m15 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"name\"><GET path=\"user/name\"/></SET>"
            "<SET path=\"id\"><GET path=\"n@id\"/></SET>"
            "<SET path=\"missing\"><GET path=\"user/nope\" default=\"dflt\"/></SET>"
            "<SET path=\"has\"><EXISTS path=\"user/name\"/></SET>"
            "<SET path=\"no\"><EXISTS path=\"user/nope\"/></SET>"
            "<SET path=\"cnt\"><COUNT path=\"list\"/></SET>"
            "</SEQ>"
        ),
        XMLform.parse(
            "<data><user><name>Ann</name></user>"
            "<n id=\"7\">42</n>"
            "<list><item>a</item><item>b</item></list></data>"
        ),
        target_registry(),
    )
    m15.run()
    t.check("get path runs", m15.status == STATUS_DONE)
    t.check("get text", path_text(m15.data(), "name") == "Ann")
    t.check("get attribute", path_text(m15.data(), "id") == "7")
    t.check("get default", path_text(m15.data(), "missing") == "dflt")
    t.check("exists true", path_text(m15.data(), "has") == "true")
    t.check("exists false", path_text(m15.data(), "no") == "false")
    t.check("count children", path_text(m15.data(), "cnt") == "2")

    var m16 = Machine(
        XMLform.parse("<SET path=\"z\"><GET path=\"nope\"/></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m16.run()
    t.check("get missing faults", m16.status == STATUS_FAULTED)
    t.check("get missing message", m16.fault.message.find("undefined path") >= 0)


    var m17 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"sum\"><ADD><NUM>2</NUM><NUM>3</NUM></ADD></SET>"
            "<SET path=\"sub\"><SUB><NUM>9</NUM><NUM>4</NUM></SUB></SET>"
            "<SET path=\"mul\"><MUL><NUM>6</NUM><NUM>7</NUM></MUL></SET>"
            "<SET path=\"div\"><DIV><NUM>7</NUM><NUM>2</NUM></DIV></SET>"
            "<SET path=\"mod\"><MOD><NUM>7</NUM><NUM>2</NUM></MOD></SET>"
            "<SET path=\"flt\"><ADD><NUM>1.5</NUM><NUM>2</NUM></ADD></SET>"
            "<SET path=\"lt\"><LT><NUM>1</NUM><NUM>2</NUM></LT></SET>"
            "<SET path=\"ge\"><GE><NUM>2</NUM><NUM>2</NUM></GE></SET>"
            "<SET path=\"ne\"><NE><NUM>1</NUM><NUM>2</NUM></NE></SET>"
            "<SET path=\"and\"><AND><EQ><NUM>1</NUM><NUM>1</NUM></EQ>"
            "<EQ><NUM>2</NUM><NUM>2</NUM></EQ></AND></SET>"
            "<SET path=\"or\"><OR><EQ><NUM>1</NUM><NUM>0</NUM></EQ>"
            "<EQ><NUM>2</NUM><NUM>2</NUM></EQ></OR></SET>"
            "<SET path=\"not\"><NOT><EQ><NUM>1</NUM><NUM>2</NUM></EQ></NOT></SET>"
            "<SET path=\"cat\"><CONCAT><TEXT>a</TEXT><NUM>1</NUM><TEXT>b</TEXT></CONCAT></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m17.run()
    t.check("arith runs", m17.status == STATUS_DONE)
    t.check("add", path_text(m17.data(), "sum") == "5")
    t.check("sub", path_text(m17.data(), "sub") == "5")
    t.check("mul", path_text(m17.data(), "mul") == "42")
    t.check("div int", path_text(m17.data(), "div") == "3")
    t.check("mod int", path_text(m17.data(), "mod") == "1")
    t.check("float add", path_text(m17.data(), "flt") == "3.5")
    t.check("lt", path_text(m17.data(), "lt") == "true")
    t.check("ge", path_text(m17.data(), "ge") == "true")
    t.check("ne", path_text(m17.data(), "ne") == "true")
    t.check("and", path_text(m17.data(), "and") == "true")
    t.check("or", path_text(m17.data(), "or") == "true")
    t.check("not", path_text(m17.data(), "not") == "true")
    t.check("concat", path_text(m17.data(), "cat") == "a1b")

    var m18 = Machine(
        XMLform.parse("<SET path=\"x\"><DIV><NUM>1</NUM><NUM>0</NUM></DIV></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m18.run()
    t.check("div by zero faults", m18.status == STATUS_FAULTED)
    t.check("div by zero message", m18.fault.message.find("division by zero") >= 0)


    var m19 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"n\"><NUM>0</NUM></SET>"
            "<WHILE><LT><GET path=\"n\"/><NUM>3</NUM></LT><BODY>"
            "<SET path=\"n\"><ADD><GET path=\"n\"/><NUM>1</NUM></ADD></SET>"
            "</BODY></WHILE>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m19.run()
    t.check("while runs", m19.status == STATUS_DONE)
    t.check("while count", path_text(m19.data(), "n") == "3")

    var m20 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"n\"><NUM>5</NUM></SET>"
            "<WHILE><LT><GET path=\"n\"/><NUM>3</NUM></LT><BODY>"
            "<SET path=\"n\"><NUM>0</NUM></SET>"
            "</BODY></WHILE></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m20.run()
    t.check("while false zero runs", m20.status == STATUS_DONE)
    t.check("while false body skipped", path_text(m20.data(), "n") == "5")

    var m21 = Machine(
        XMLform.parse(
            "<WHILE><EQ><NUM>1</NUM><NUM>1</NUM></EQ><BODY/></WHILE>"
        ),
        XMLform("data"),
        target_registry(),
        limits=MachineLimits(fuel=20),
    )
    m21.run()
    t.check("while budget suspends", m21.status == STATUS_SUSPENDED)
    t.check("while budget code", m21.fault_code() == "budget")


    var m22 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"n\"><NUM>0</NUM></SET>"
            "<WHILE><LT><GET path=\"n\"/><NUM>5</NUM></LT><BODY>"
            "<SET path=\"n\"><ADD><GET path=\"n\"/><NUM>1</NUM></ADD></SET>"
            "<IF><EQ><GET path=\"n\"/><NUM>2</NUM></EQ><THEN><BREAK/></THEN></IF>"
            "</BODY></WHILE>"
            "<SET path=\"after\"><TEXT>ok</TEXT></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m22.run()
    t.check("break runs", m22.status == STATUS_DONE)
    t.check("break stops loop", path_text(m22.data(), "n") == "2")
    t.check("break continues after loop", path_text(m22.data(), "after") == "ok")

    var m23 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"n\"><NUM>0</NUM></SET>"
            "<SET path=\"sum\"><NUM>0</NUM></SET>"
            "<WHILE><LT><GET path=\"n\"/><NUM>3</NUM></LT><BODY>"
            "<SET path=\"n\"><ADD><GET path=\"n\"/><NUM>1</NUM></ADD></SET>"
            "<IF><EQ><GET path=\"n\"/><NUM>2</NUM></EQ><THEN><CONTINUE/></THEN></IF>"
            "<SET path=\"sum\"><ADD><GET path=\"sum\"/><NUM>10</NUM></ADD></SET>"
            "</BODY></WHILE>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m23.run()
    t.check("continue runs", m23.status == STATUS_DONE)
    t.check("continue count", path_text(m23.data(), "n") == "3")
    t.check("continue skipped body", path_text(m23.data(), "sum") == "20")

    var bare_break_static = False
    try:
        _ = Machine(
            XMLform.parse("<SEQ><BREAK/></SEQ>"),
            XMLform("data"),
            target_registry(),
        )
    except e:
        bare_break_static = String(e).find("outside a loop") >= 0
    t.check("bare break is a static fault", bare_break_static)


    var m25 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"sum\"><NUM>0</NUM></SET>"
            "<FOR var=\"i\"><FROM><NUM>1</NUM></FROM><TO><NUM>3</NUM></TO><BODY>"
            "<SET path=\"sum\"><ADD><GET path=\"sum\"/><GET path=\"i\"/></ADD></SET>"
            "</BODY></FOR>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m25.run()
    t.check("for runs", m25.status == STATUS_DONE)
    t.check("for sums range", path_text(m25.data(), "sum") == "6")

    var m26 = Machine(
        XMLform.parse(
            "<FOR var=\"i\"><FROM><NUM>3</NUM></FROM><TO><NUM>1</NUM></TO>"
            "<BODY><SET path=\"ran\"><TEXT>yes</TEXT></SET></BODY></FOR>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m26.run()
    t.check("for empty range DONE", m26.status == STATUS_DONE)
    t.check("for empty range skips body", path_text(m26.data(), "ran") == "")

    var m27 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"n\"><NUM>0</NUM></SET>"
            "<FOR var=\"i\"><FROM><NUM>1</NUM></FROM><TO><NUM>5</NUM></TO><BODY>"
            "<IF><EQ><GET path=\"i\"/><NUM>3</NUM></EQ><THEN><BREAK/></THEN></IF>"
            "<SET path=\"n\"><GET path=\"i\"/></SET>"
            "</BODY></FOR></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m27.run()
    t.check("for break DONE", m27.status == STATUS_DONE)
    t.check("for break stops", path_text(m27.data(), "n") == "2")

    var m28 = Machine(
        XMLform.parse(
            "<FOREACH path=\"items\" var=\"it\"><BODY>"
            "<SET path=\"log\"><CONCAT><GET path=\"log\"/><GET path=\"it/name\"/></CONCAT></SET>"
            "</BODY></FOREACH>"
        ),
        XMLform.parse(
            "<data><items><item><name>a</name></item><item><name>b</name></item>"
            "</items><log></log></data>"
        ),
        target_registry(),
    )
    m28.run()
    t.check("foreach runs", m28.status == STATUS_DONE)
    t.check("foreach binds element", path_text(m28.data(), "log") == "ab")

    var m29 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"log\"><TEXT></TEXT></SET>"
            "<FOREACH path=\"items\" var=\"it\"><BODY>"
            "<IF><EQ><GET path=\"it/name\"/><NUM>2</NUM></EQ><THEN><CONTINUE/></THEN></IF>"
            "<SET path=\"log\"><CONCAT><GET path=\"log\"/><GET path=\"it/name\"/></CONCAT></SET>"
            "</BODY></FOREACH></SEQ>"
        ),
        XMLform.parse(
            "<data><items><item><name>1</name></item><item><name>2</name></item>"
            "<item><name>3</name></item></items><log></log></data>"
        ),
        target_registry(),
    )
    m29.run()
    t.check("foreach continue DONE", m29.status == STATUS_DONE)
    t.check("foreach continue skips", path_text(m29.data(), "log") == "13")


    var m30 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"len\"><LEN><TEXT>h\u00e9llo</TEXT></LEN></SET>"
            "<SET path=\"sub\"><SUBSTR><TEXT>abcdef</TEXT><NUM>2</NUM><NUM>3</NUM></SUBSTR></SET>"
            "<SET path=\"has\"><CONTAINS><TEXT>hello</TEXT><TEXT>ell</TEXT></CONTAINS></SET>"
            "<SET path=\"sw\"><STARTS_WITH><TEXT>hello</TEXT><TEXT>he</TEXT></STARTS_WITH></SET>"
            "<SET path=\"ew\"><ENDS_WITH><TEXT>hello</TEXT><TEXT>lo</TEXT></ENDS_WITH></SET>"
            "<SET path=\"up\"><UPPER><TEXT>ab</TEXT></UPPER></SET>"
            "<SET path=\"low\"><LOWER><TEXT>AB</TEXT></LOWER></SET>"
            "<SET path=\"tr\"><TRIM><TEXT>  x  </TEXT></TRIM></SET>"
            "<SET path=\"rep\"><REPLACE><TEXT>a-b-c</TEXT><TEXT>-</TEXT><TEXT>+</TEXT></REPLACE></SET>"
            "<SET path=\"idx\"><INDEX_OF><TEXT>abcabc</TEXT><TEXT>c</TEXT></INDEX_OF></SET>"
            "<SET path=\"q\"><QUOT><NUM>7</NUM><NUM>2</NUM></QUOT></SET>"
            "<SET path=\"tf\"><TO_FLOAT><NUM>5</NUM></TO_FLOAT></SET>"
            "<SET path=\"fl\"><FLOOR><NUM>-2.5</NUM></FLOOR></SET>"
            "<SET path=\"ce\"><CEIL><NUM>-2.5</NUM></CEIL></SET>"
            "<SET path=\"ro\"><ROUND><NUM>2.5</NUM></ROUND></SET>"
            "<SET path=\"tc\"><TRUNC><NUM>-2.5</NUM></TRUNC></SET>"
            "<SET path=\"join\"><JOIN path=\"words\" sep=\",\"/></SET>"
            "</SEQ>"
        ),
        XMLform.parse("<data><words><w>a</w><w>b</w></words></data>"),
        target_registry(),
    )
    m30.run()
    t.check("strings run", m30.status == STATUS_DONE)
    t.check("len codepoints", path_text(m30.data(), "len") == "5")
    t.check("substr", path_text(m30.data(), "sub") == "bcd")
    t.check("contains", path_text(m30.data(), "has") == "true")
    t.check("starts_with", path_text(m30.data(), "sw") == "true")
    t.check("ends_with", path_text(m30.data(), "ew") == "true")
    t.check("upper", path_text(m30.data(), "up") == "AB")
    t.check("lower", path_text(m30.data(), "low") == "ab")
    t.check("trim", path_text(m30.data(), "tr") == "x")
    t.check("replace", path_text(m30.data(), "rep") == "a+b+c")
    t.check("index_of", path_text(m30.data(), "idx") == "3")
    t.check("quot", path_text(m30.data(), "q") == "3.5")
    t.check("to_float", path_text(m30.data(), "tf") == "5.0")
    t.check("floor", path_text(m30.data(), "fl") == "-3")
    t.check("ceil", path_text(m30.data(), "ce") == "-2")
    t.check("round half even", path_text(m30.data(), "ro") == "2")
    t.check("trunc", path_text(m30.data(), "tc") == "-2")
    t.check("join", path_text(m30.data(), "join") == "a,b")


    var m31 = Machine(
        XMLform.parse("<FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL>"),
        XMLform("data"),
        target_registry(),
    )
    m31.run()
    t.check("fail faults", m31.status == STATUS_FAULTED)
    t.check("fail code parsed", m31.fault_code() == "user")
    t.check("fail message", m31.fault.message == "boom")

    var m32 = Machine(
        XMLform.parse("<SEQ><SET path=\"a\"><TEXT>x</TEXT></SET>"
                      "<FAIL><TEXT>denied</TEXT><TEXT>nope</TEXT></FAIL></SEQ>"),
        XMLform("data"),
        target_registry(),
    )
    m32.run()
    t.check("fail after work faults", m32.status == STATUS_FAULTED)
    t.check("fail keeps earlier writes", path_text(m32.data(), "a") == "x")
    t.check("fail code denied", m32.fault_code() == "denied")

    var m33 = Machine(
        XMLform.parse("<SET path=\"z\"><GET path=\"nope\"/></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m33.run()
    t.check("get fault code path", m33.fault_code() == "path")

    var m34 = Machine(
        XMLform.parse("<SET path=\"z\"><DIV><NUM>1</NUM><NUM>0</NUM></DIV></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m34.run()
    t.check("div fault code arith", m34.fault_code() == "arith")


    var m35 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<SET path=\"log\"><TEXT></TEXT></SET>"
            "<TRY><BODY>"
            "<SET path=\"log\"><CONCAT><GET path=\"log\"/><TEXT>body</TEXT></CONCAT></SET>"
            "<FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL>"
            "</BODY>"
            "<CATCH code=\"user\"><SET path=\"log\">"
            "<CONCAT><GET path=\"log\"/><TEXT>catch</TEXT></CONCAT></SET></CATCH>"
            "<FINALLY><SET path=\"log\">"
            "<CONCAT><GET path=\"log\"/><TEXT>finally</TEXT></CONCAT></SET></FINALLY>"
            "</TRY>"
            "<SET path=\"after\"><TEXT>ok</TEXT></SET>"
            "</SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m35.run()
    t.check("try catch DONE", m35.status == STATUS_DONE)
    t.check("try log order", path_text(m35.data(), "log") == "bodycatchfinally")
    t.check("try continues after", path_text(m35.data(), "after") == "ok")

    var m36 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"log\"><TEXT></TEXT></SET>"
            "<TRY><BODY><FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL></BODY>"
            "<CATCH code=\"native\"><SET path=\"log\"><TEXT>wrong</TEXT></SET></CATCH>"
            "<FINALLY><SET path=\"log\"><CONCAT><GET path=\"log\"/>"
            "<TEXT>fin</TEXT></CONCAT></SET></FINALLY></TRY></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m36.run()
    t.check("unmatched catch faults", m36.status == STATUS_FAULTED)
    t.check("unmatched catch code", m36.fault_code() == "user")
    t.check("unmatched catch ran finally", path_text(m36.data(), "log") == "fin")

    var bad_catch_static = False
    try:
        _ = Machine(
            XMLform.parse(
                "<TRY><BODY><FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL></BODY>"
                "<CATCH code=\"other\"><SET path=\"log\"><TEXT>no</TEXT></SET></CATCH></TRY>"
            ),
            XMLform("data"),
            target_registry(),
        )
    except e:
        bad_catch_static = String(e).find("uncatchable CATCH code") >= 0
    t.check("uncatchable CATCH is static", bad_catch_static)

    var m37 = Machine(
        XMLform.parse(
            "<TRY><BODY><FAIL><TEXT>any</TEXT><TEXT>x</TEXT></FAIL></BODY>"
            "<CATCH code=\"*\"><SET path=\"caught\"><TEXT>yes</TEXT></SET></CATCH></TRY>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m37.run()
    t.check("catch-all DONE", m37.status == STATUS_DONE)
    t.check("catch-all caught", path_text(m37.data(), "caught") == "yes")

    var m38 = Machine(
        XMLform.parse(
            "<TRY><BODY><SET path=\"x\"><TEXT>v</TEXT></SET></BODY>"
            "<FINALLY><SET path=\"fin\"><TEXT>yes</TEXT></SET></FINALLY></TRY>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m38.run()
    t.check("try success DONE", m38.status == STATUS_DONE)
    t.check("try success body", path_text(m38.data(), "x") == "v")
    t.check("try success finally", path_text(m38.data(), "fin") == "yes")

    var m39 = Machine(
        XMLform.parse(
            "<TRY><BODY><FAIL><TEXT>user</TEXT><TEXT>x</TEXT></FAIL></BODY>"
            "<CATCH code=\"user\"><FAIL><TEXT>native</TEXT><TEXT>y</TEXT></FAIL></CATCH>"
            "<FINALLY><SET path=\"fin\"><TEXT>yes</TEXT></SET></FINALLY></TRY>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m39.run()
    t.check("fault in catch faults", m39.status == STATUS_FAULTED)
    t.check("fault in catch code", m39.fault_code() == "native")
    t.check("fault in catch finally", path_text(m39.data(), "fin") == "yes")


    var m40 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"before\"><TEXT>1</TEXT></SET>"
            "<RETURN><NUM>42</NUM></RETURN>"
            "<SET path=\"after\"><TEXT>2</TEXT></SET></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m40.run()
    t.check("return DONE", m40.status == STATUS_DONE)
    t.check("return value", m40.has_result() and m40.result().canonical() == "42")
    t.check("return stops seq", path_text(m40.data(), "before") == "1")
    t.check("return skips after", path_text(m40.data(), "after") == "")

    var m41 = Machine(
        XMLform.parse(
            "<TRY><BODY><RETURN><TEXT>early</TEXT></RETURN></BODY>"
            "<FINALLY><SET path=\"fin\"><TEXT>yes</TEXT></SET></FINALLY></TRY>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m41.run()
    t.check("return through finally DONE", m41.status == STATUS_DONE)
    t.check("return through finally value", m41.result().canonical() == "early")
    t.check("return through finally ran", path_text(m41.data(), "fin") == "yes")

    var m42 = Machine(
        XMLform.parse("<RETURN/>"), XMLform("data"), target_registry()
    )
    m42.run()
    t.check("bare return DONE", m42.status == STATUS_DONE)
    t.check("bare return empty", m42.result().canonical() == "")


    var m43 = Machine(
        XMLform.parse(
            "<SEQ><COPY from=\"src\" to=\"dst\" as=\"copied\"/>"
            "<SET path=\"got\"><GET path=\"dst/copied/item\"/></SET></SEQ>"
        ),
        XMLform.parse("<DOC><src><item>a</item></src><dst></dst></DOC>"),
        target_registry(),
    )
    m43.run()
    t.check("copy DONE", m43.status == STATUS_DONE)
    t.check("copy renamed child", path_text(m43.data(), "got") == "a")

    var m44 = Machine(
        XMLform.parse(
            "<SEQ>"
            "<APPEND path=\"list\" tag=\"entry\"><TEXT>hi</TEXT></APPEND>"
            "<APPEND path=\"list\" tag=\"entry\"><TEXT>yo</TEXT></APPEND>"
            "<SET path=\"n\"><COUNT path=\"list\"/></SET></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m44.run()
    t.check("append DONE", m44.status == STATUS_DONE)
    t.check("append count", path_text(m44.data(), "n") == "2")

    var m45 = Machine(
        XMLform.parse(
            "<SEQ><REMOVE path=\"src\"/>"
            "<SET path=\"gone\"><EXISTS path=\"src\"/></SET></SEQ>"
        ),
        XMLform.parse("<DOC><src><item>a</item></src></DOC>"),
        target_registry(),
    )
    m45.run()
    t.check("remove DONE", m45.status == STATUS_DONE)
    t.check("remove gone", path_text(m45.data(), "gone") == "false")

    var m46 = Machine(
        XMLform.parse(
            "<SEQ><SPLIT into=\"parts\" sep=\",\" tag=\"p\">"
            "<TEXT>a,b,c</TEXT></SPLIT>"
            "<SET path=\"n\"><COUNT path=\"parts\"/></SET></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m46.run()
    t.check("split DONE", m46.status == STATUS_DONE)
    t.check("split count", path_text(m46.data(), "n") == "3")

    var m47 = Machine(
        XMLform.parse(
            "<SEQ><PRINT><TEXT>hello</TEXT></PRINT>"
            "<PRINT><TEXT>world</TEXT></PRINT></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m47.run()
    t.check("print DONE", m47.status == STATUS_DONE)
    t.check("print captured", m47.output_text() == "helloworld")


    var call_sources = List[XMLform]()
    call_sources.append(
        XMLform.parse(
            "<SEQ><CALL rule=\"sub\"/>"
            "<SET path=\"after\"><TEXT>yes</TEXT></SET></SEQ>"
        )
    )
    call_sources.append(
        XMLform.parse(
            "<SEQ name=\"sub\"><SET path=\"x\"><TEXT>v</TEXT></SET>"
            "<RETURN><TEXT>r</TEXT></RETURN></SEQ>"
        )
    )
    var call_program = Program(call_sources^, target_registry())
    var m48 = Machine(call_program^, XMLform("data"))
    m48.run()
    t.check("call DONE", m48.status == STATUS_DONE)
    t.check("call ran callee", path_text(m48.data(), "x") == "v")
    t.check("call continued caller", path_text(m48.data(), "after") == "yes")
    t.check("call captured return", m48.call_result().canonical() == "r")
    t.check("call cleared return", not m48.has_result())

    var plain_sources = List[XMLform]()
    plain_sources.append(
        XMLform.parse(
            "<SEQ><CALL rule=\"plain\"/>"
            "<SET path=\"after\"><TEXT>ok</TEXT></SET></SEQ>"
        )
    )
    plain_sources.append(
        XMLform.parse("<SEQ name=\"plain\"><SET path=\"p\"><TEXT>1</TEXT></SET></SEQ>")
    )
    var plain_program = Program(plain_sources^, target_registry())
    var m49 = Machine(plain_program^, XMLform("data"))
    m49.run()
    t.check("call plain DONE", m49.status == STATUS_DONE)
    t.check("call plain ran", path_text(m49.data(), "p") == "1")
    t.check("call plain continued", path_text(m49.data(), "after") == "ok")
    t.check("call plain no result", not m49.has_result())

    var fin_sources = List[XMLform]()
    fin_sources.append(XMLform.parse("<SEQ><CALL rule=\"fin\"/></SEQ>"))
    fin_sources.append(
        XMLform.parse(
            "<SEQ name=\"fin\"><TRY><BODY><RETURN><TEXT>z</TEXT></RETURN></BODY>"
            "<FINALLY><SET path=\"callee_fin\"><TEXT>yes</TEXT></SET></FINALLY></TRY></SEQ>"
        )
    )
    var fin_program = Program(fin_sources^, target_registry())
    var m50 = Machine(fin_program^, XMLform("data"))
    m50.run()
    t.check("call fin DONE", m50.status == STATUS_DONE)
    t.check("call fin ran finally", path_text(m50.data(), "callee_fin") == "yes")
    t.check("call fin result", m50.call_result().canonical() == "z")


    var arg_sources = List[XMLform]()
    arg_sources.append(
        XMLform.parse(
            "<SEQ><CALL rule=\"add\" into=\"answer\">"
            "<ARG name=\"a\"><NUM>2</NUM></ARG>"
            "<ARG name=\"b\"><NUM>3</NUM></ARG></CALL>"
            "<SET path=\"after\"><GET path=\"answer\"/></SET></SEQ>"
        )
    )
    arg_sources.append(
        XMLform.parse(
            "<SEQ name=\"add\"><RETURN><ADD><GET path=\"a\"/>"
            "<GET path=\"b\"/></ADD></RETURN></SEQ>"
        )
    )
    var arg_program = Program(arg_sources^, target_registry())
    var m51 = Machine(arg_program^, XMLform("data"))
    m51.run()
    t.check("call args DONE", m51.status == STATUS_DONE)
    t.check("call args into", path_text(m51.data(), "answer") == "5")
    t.check("call args readable", path_text(m51.data(), "after") == "5")

    var shadow_sources = List[XMLform]()
    shadow_sources.append(
        XMLform.parse(
            "<SEQ><CALL rule=\"param\" into=\"got\">"
            "<ARG name=\"a\"><NUM>2</NUM></ARG></CALL></SEQ>"
        )
    )
    shadow_sources.append(
        XMLform.parse("<SEQ name=\"param\"><RETURN><GET path=\"a\"/></RETURN></SEQ>")
    )
    var shadow_program = Program(shadow_sources^, target_registry())
    var m52 = Machine(shadow_program^, XMLform.parse("<data><a>100</a></data>"))
    m52.run()
    t.check("scope shadows data", path_text(m52.data(), "got") == "2")

    var rec_sources = List[XMLform]()
    rec_sources.append(
        XMLform.parse(
            "<SEQ><CALL rule=\"sum\" into=\"answer\">"
            "<ARG name=\"n\"><NUM>3</NUM></ARG></CALL></SEQ>"
        )
    )
    rec_sources.append(
        XMLform.parse(
            "<SEQ name=\"sum\"><IF>"
            "<EQ><GET path=\"n\"/><NUM>0</NUM></EQ>"
            "<THEN><RETURN><NUM>0</NUM></RETURN></THEN>"
            "<ELSE><CALL rule=\"sum\" into=\"s\">"
            "<ARG name=\"n\"><SUB><GET path=\"n\"/><NUM>1</NUM></SUB></ARG>"
            "</CALL><RETURN><ADD><GET path=\"n\"/><GET path=\"s\"/></ADD>"
            "</RETURN></ELSE></IF></SEQ>"
        )
    )
    var rec_program = Program(rec_sources^, target_registry())
    var m53 = Machine(rec_program^, XMLform("data"))
    m53.run()
    t.check("recursive call DONE", m53.status == STATUS_DONE)
    t.check("recursive call result", path_text(m53.data(), "answer") == "6")


    var gcd_sources = List[XMLform]()
    gcd_sources.append(
        XMLform.parse(
            "<SEQ><CALL rule=\"gcd\" into=\"answer\">"
            "<ARG name=\"a\"><GET path=\"a\"/></ARG>"
            "<ARG name=\"b\"><GET path=\"b\"/></ARG></CALL></SEQ>"
        )
    )
    gcd_sources.append(
        XMLform.parse(
            "<SEQ name=\"gcd\"><IF>"
            "<EQ><GET path=\"b\"/><NUM>0</NUM></EQ>"
            "<THEN><RETURN><GET path=\"a\"/></RETURN></THEN>"
            "<ELSE><CALL rule=\"gcd\" into=\"r\">"
            "<ARG name=\"a\"><GET path=\"b\"/></ARG>"
            "<ARG name=\"b\"><MOD><GET path=\"a\"/><GET path=\"b\"/></MOD></ARG>"
            "</CALL><RETURN><GET path=\"r\"/></RETURN></ELSE></IF></SEQ>"
        )
    )
    var gcd_program = Program(gcd_sources^, target_registry())
    var m54 = Machine(
        gcd_program^, XMLform.parse("<data><a>48</a><b>18</b></data>")
    )
    m54.run()
    t.check("gcd DONE", m54.status == STATUS_DONE)
    t.check("gcd result", path_text(m54.data(), "answer") == "6")


    var m55 = Machine(
        XMLform.parse("<SEQ><SET path=\"c\"><CHAR code=\"65\"/></SET></SEQ>"),
        XMLform("data"),
        target_registry(),
    )
    m55.run()
    t.check("char DONE", m55.status == STATUS_DONE)
    t.check("char value", path_text(m55.data(), "c") == "A")

    var m56 = Machine(
        XMLform.parse("<SET path=\"x\"><CHAR code=\"0\"/></SET>"),
        XMLform("data"),
        target_registry(),
    )
    m56.run()
    t.check("bad char faults", m56.status == STATUS_FAULTED)
    t.check("bad char code", m56.fault_code() == "type")

    # MachineLimits: fuel is per slice, depth and output are hard caps.
    var m57 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"a\"><NUM>1</NUM></SET>"
            "<SET path=\"b\"><NUM>2</NUM></SET></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
        MachineLimits(fuel=1),
    )
    m57.run()
    t.check("limits fuel suspends", m57.status == STATUS_SUSPENDED)
    m57.run_slice(10)
    t.check("run_slice resumes", m57.status == STATUS_DONE)

    var m57b = Machine(
        XMLform.parse(
            "<WHILE><LT><GET path=\"n\"/><NUM>3</NUM></LT><BODY>"
            "<SET path=\"n\"><ADD><GET path=\"n\"/><NUM>1</NUM></ADD></SET>"
            "</BODY></WHILE>"
        ),
        XMLform.parse("<data><n>0</n></data>"),
        target_registry(),
        MachineLimits(fuel=4),
    )
    m57b.run()
    while m57b.status == STATUS_SUSPENDED:
        m57b.run_slice(4)
    t.check("run_slice continues loop", path_text(m57b.data(), "n") == "3")

    var m58 = Machine(
        XMLform.parse("<SEQ><SEQ><SEQ><SET path=\"x\"><NUM>1</NUM></SET></SEQ></SEQ></SEQ>"),
        XMLform("data"),
        target_registry(),
        MachineLimits(fuel=1000, max_call_depth=2),
    )
    m58.run()
    t.check(
        "limits depth faults",
        m58.status == STATUS_FAULTED and m58.fault_code() == "depth",
    )

    var m59 = Machine(
        XMLform.parse("<PRINT><TEXT>abcdef</TEXT></PRINT>"),
        XMLform("data"),
        target_registry(),
        MachineLimits(fuel=1000, max_output_bytes=3),
    )
    m59.run()
    t.check(
        "limits output faults",
        m59.status == STATUS_FAULTED and m59.fault_code() == "limit",
    )

    var m60 = Machine(
        XMLform.parse("<SET path=\"x\"><ADD><NUM>2</NUM><NUM>3</NUM></ADD></SET>"),
        XMLform("data"),
        target_registry(),
    )
    var eval_node = XMLform("ADD")
    for child in m60.code.ptr[].units[m60.code.ptr[].entry_unit].tree.children():
        eval_node = child.copy()
        break
    t.check("eval surface", m60.eval_int(eval_node) == 5)

    # `$out`: writable result document; CALL gets its own and restores it.
    var out_sources = List[XMLform]()
    out_sources.append(
        XMLform.parse(
            "<SEQ><SET path=\"$out/before\"><TEXT>b</TEXT></SET>"
            "<CALL rule=\"w\"/>"
            "<SET path=\"$out/after\"><TEXT>a</TEXT></SET></SEQ>"
        )
    )
    out_sources.append(
        XMLform.parse(
            "<SEQ name=\"w\"><SET path=\"$out/inside\"><TEXT>i</TEXT></SET></SEQ>"
        )
    )
    var m61 = Machine(
        Program(out_sources^, target_registry()), XMLform("data")
    )
    m61.run()
    var out_doc = m61.result_doc()
    t.check("$out DONE", m61.status == STATUS_DONE)
    t.check("$out before kept", path_text(out_doc, "before") == "b")
    t.check("$out call isolated", path_text(out_doc, "inside") == "")
    t.check("$out after kept", path_text(out_doc, "after") == "a")

    var m62 = Machine(
        XMLform.parse("<RETURN><TEXT>7</TEXT></RETURN>"),
        XMLform("data"),
        target_registry(),
    )
    m62.run()
    t.check("return mirrors into $out", x_text(m62.result_doc()) == "7")

    var m63 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"x\"><TEXT>1</TEXT></SET>"
            "<SET path=\"$out/y\"><TEXT>2</TEXT></SET></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m63.run()
    m63.set_scope(XMLform.parse("<in><a>2</a></in>"), XMLform("msg"))
    m63.restart()
    t.check("restart clears $out", path_text(m63.result_doc(), "y") == "")
    t.check("restart keeps data", path_text(m63.data(), "x") == "1")

    var m64 = Machine(
        XMLform.parse(
            "<SEQ><SET path=\"$this/a\"><NUM>1</NUM></SET>"
            "<RETURN><GET path=\"$this/a\"/></RETURN></SEQ>"
        ),
        XMLform("data"),
        target_registry(),
    )
    m64.run()
    t.check("$this write", path_text(m64.data(), "a") == "1")
    t.check("$this read", m64.result().canonical() == "1")

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_activation_loop failed")
