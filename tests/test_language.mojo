# Ported language conformance on the target kernel.
#
# This is the portable subset of the retired legacy `test_core`: values,
# numbers, paths, control flow, data ops, strings, faults, calls, and pure
# native invocation. Legacy-only coverage (frames, edit, FSM, effect parts,
# named result grafting, sandbox, rules-document isolation, static grammar
# validation, limits) is intentionally not ported.
from std.memory import bitcast
from std.math import isfinite

from mxtree import XMLform
from mxlang import (
    KIND_FLOAT,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_SUSPENDED,
    EffectResult,
    Invokable,
    InvokableTable,
    Machine,
    MachineLimits,
    NativeCtx,
    Program,
    Value,
    CapabilitySet,
    all_capabilities,
    canonical_float,
    capability_policy,
    embedding_authoring_registry,
    get_path,
    native_spec,
    parse_data_xml,
    parse_number,
    x_attr,
    x_child,
    x_tag,
    x_text,
)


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


struct Echo(Invokable):
    comptime NAME: StaticString = "Echo"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        _ = output.setText(input.toString())


struct Writer(Invokable):
    comptime NAME: StaticString = "Writer"
    comptime CAPS: StaticString = "write"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        _ = output.setText(input.toString())


def wf(body: String) -> String:
    return "<SEQ>" + body + "</SEQ>"


def rules(body: String = "") -> String:
    return "<xrules>" + body + "</xrules>"


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def machine(
    body: String,
    rules_xml: String = "",
    data_xml: String = "<data/>",
    max_steps: Int = 100000,
) raises -> Machine:
    var sources = List[XMLform]()
    sources.append(XMLform.parse(wf(body)))
    if rules_xml.byte_length() > 0 and rules_xml != "<xrules/>":
        sources.append(XMLform.parse(rules_xml))
    var program = Program(sources^, embedding_authoring_registry().freeze())
    return Machine(program^, XMLform.parse(data_xml), limits=MachineLimits(fuel=max_steps))


def invoke_machine(
    body: String,
    data_xml: String = "<data/>",
    table: InvokableTable = InvokableTable(),
    allowed_caps: CapabilitySet = all_capabilities(),
) raises -> Machine:
    var registry = embedding_authoring_registry()
    registry.invokable = table.copy()
    registry.allowed_caps = allowed_caps.copy()
    return Machine(
        XMLform.parse(wf(body)),
        XMLform.parse(data_xml),
        registry.freeze(),
    )


def run(
    body: String,
    rules_xml: String = "",
    data_xml: String = "<data/>",
    max_steps: Int = 100000,
) raises -> XMLform:
    var m = machine(body, rules_xml, data_xml, max_steps)
    m.run()
    return m.data()


def run_out(body: String) raises -> String:
    var m = machine(body)
    m.run()
    return m.output_text()


def error_of(
    body: String,
    rules_xml: String = "",
    data_xml: String = "<data/>",
    max_steps: Int = 100000,
) raises -> String:
    try:
        var m = machine(body, rules_xml, data_xml, max_steps)
        m.run()
        if m.fault.code.byte_length() > 0:
            return m.fault.code + ": " + m.fault.message
    except e:
        return String(e)
    return String("")


def fault_code_of(
    body: String,
    rules_xml: String = "",
    data_xml: String = "<data/>",
    max_steps: Int = 100000,
) raises -> String:
    try:
        var m = machine(body, rules_xml, data_xml, max_steps)
        m.run()
        return m.fault_code()
    except e:
        var text = String(e)
        var hit = text.find(": ")
        if hit:
            return String(text[byte=0 : hit.value()])
        return String("fault")


def fails(
    body: String,
    needle: String,
    rules_xml: String = "",
    data_xml: String = "<data/>",
) raises -> Bool:
    var err = error_of(body, rules_xml, data_xml)
    return needle in err


def load_fails(body: String, needle: String) raises -> Bool:
    try:
        _ = machine(body)
    except e:
        return needle in String(e)
    return False


struct FloatRng(Movable):
    var s: UInt64

    def __init__(out self, seed: UInt64):
        self.s = seed

    def next(mut self) -> UInt64:
        self.s = self.s * 6364136223846793005 + 1442695040888963407
        return self.s


def test_values(mut t: Tally) raises:
    print("values and arithmetic")
    var d = run("<SET path='x'><NUM>5</NUM></SET>")
    t.eq("set stores canonical int", val(d, "x"), "5")
    d = run("<SET path='a/b/c'><TEXT>deep</TEXT></SET>")
    t.eq("set creates nested path", val(d, "a/b/c"), "deep")
    d = run("<SET path='y'><GET path='nope' default='7'/></SET>")
    t.eq("get default", val(d, "y"), "7")
    d = run(
        "<SET path='e'><EXISTS path='a'/></SET><SET path='f'><EXISTS path='a/b'/></SET>",
        "",
        "<data><a/></data>",
    )
    t.eq("exists true", val(d, "e"), "true")
    t.eq("exists false", val(d, "f"), "false")
    d = run(
        "<SET path='a'><ADD><NUM>2</NUM><NUM>3</NUM></ADD></SET>"
        "<SET path='b'><SUB><NUM>2</NUM><NUM>5</NUM></SUB></SET>"
        "<SET path='c'><MUL><NUM>4</NUM><NUM>6</NUM></MUL></SET>"
        "<SET path='d'><DIV><NUM>-7</NUM><NUM>2</NUM></DIV></SET>"
        "<SET path='e'><DIV><NUM>7</NUM><NUM>-2</NUM></DIV></SET>"
        "<SET path='f'><MOD><NUM>-7</NUM><NUM>2</NUM></MOD></SET>"
        "<SET path='g'><MOD><NUM>7</NUM><NUM>-2</NUM></MOD></SET>"
    )
    t.eq("add", val(d, "a"), "5")
    t.eq("sub negative", val(d, "b"), "-3")
    t.eq("mul", val(d, "c"), "24")
    t.eq("floor div -7/2", val(d, "d"), "-4")
    t.eq("floor div 7/-2", val(d, "e"), "-4")
    t.eq("floor mod -7%2", val(d, "f"), "1")
    t.eq("floor mod 7%-2", val(d, "g"), "-1")
    t.check("add overflow", fails("<SET path='x'><ADD><NUM>9223372036854775807</NUM><NUM>1</NUM></ADD></SET>", "arith"))
    t.check("sub overflow", fails("<SET path='x'><SUB><NUM>-9223372036854775808</NUM><NUM>1</NUM></SUB></SET>", "arith"))
    t.check("mul overflow", fails("<SET path='x'><MUL><NUM>-9223372036854775808</NUM><NUM>-1</NUM></MUL></SET>", "arith"))
    t.check("div zero", fails("<SET path='x'><DIV><NUM>1</NUM><NUM>0</NUM></DIV></SET>", "arith"))
    t.check("text to int is explicit", fails("<SET path='x'><ADD><TEXT>abc</TEXT><NUM>1</NUM></ADD></SET>", "type"))


def test_floats(mut t: Tally) raises:
    print("floats")
    var d = run(
        "<SET path='a'><NUM>1.</NUM></SET>"
        "<SET path='b'><NUM>.5</NUM></SET>"
        "<SET path='c'><NUM>1e3</NUM></SET>"
        "<SET path='d'><NUM>-2.5E-3</NUM></SET>"
        "<SET path='e'><NUM>-0.0</NUM></SET>"
        "<SET path='f'><NUM>1e16</NUM></SET>"
        "<SET path='g'><NUM>1.5e-7</NUM></SET>"
    )
    t.eq("float literal 1.", val(d, "a"), "1.0")
    t.eq("float literal .5", val(d, "b"), "0.5")
    t.eq("float literal exponent", val(d, "c"), "1000.0")
    t.eq("float literal negative exponent", val(d, "d"), "-0.0025")
    t.eq("negative zero renders", val(d, "e"), "-0.0")
    t.eq("float exponent layout", val(d, "f"), "1e+16")
    t.eq("float small exponent layout", val(d, "g"), "1.5e-07")

    d = run(
        "<SET path='a'><ADD><NUM>1</NUM><NUM>2.5</NUM></ADD></SET>"
        "<SET path='b'><SUB><NUM>2.5</NUM><NUM>1</NUM></SUB></SET>"
        "<SET path='c'><MUL><NUM>2.5</NUM><NUM>2</NUM></MUL></SET>"
        "<SET path='d'><ADD><NUM>0.1</NUM><NUM>0.2</NUM></ADD></SET>"
        "<SET path='e'><QUOT><NUM>5</NUM><NUM>2</NUM></QUOT></SET>"
        "<SET path='f'><QUOT><NUM>1</NUM><NUM>3</NUM></QUOT></SET>"
    )
    t.eq("mixed add promotes", val(d, "a"), "3.5")
    t.eq("mixed sub promotes", val(d, "b"), "1.5")
    t.eq("mixed mul promotes", val(d, "c"), "5.0")
    t.eq("canonical float sum", val(d, "d"), "0.30000000000000004")
    t.eq("quot", val(d, "e"), "2.5")
    t.eq("quot repeating", val(d, "f"), "0.3333333333333333")

    d = run(
        "<SET path='a'><TO_FLOAT><NUM>5</NUM></TO_FLOAT></SET>"
        "<SET path='b'><FLOOR><NUM>-2.5</NUM></FLOOR></SET>"
        "<SET path='c'><CEIL><NUM>-2.5</NUM></CEIL></SET>"
        "<SET path='d'><TRUNC><NUM>-2.5</NUM></TRUNC></SET>"
        "<SET path='e'><ROUND><NUM>2.5</NUM></ROUND></SET>"
        "<SET path='f'><ROUND><NUM>3.5</NUM></ROUND></SET>"
        "<SET path='g'><ROUND><NUM>-2.5</NUM></ROUND></SET>"
    )
    t.eq("to float", val(d, "a"), "5.0")
    t.eq("floor", val(d, "b"), "-3")
    t.eq("ceil", val(d, "c"), "-2")
    t.eq("trunc", val(d, "d"), "-2")
    t.eq("round ties to even down", val(d, "e"), "2")
    t.eq("round ties to even up", val(d, "f"), "4")
    t.eq("round negative ties", val(d, "g"), "-2")

    d = run(
        "<SET path='a'><EQ><NUM>05</NUM><NUM>5.0</NUM></EQ></SET>"
        "<SET path='b'><EQ><NUM>9007199254740993</NUM><NUM>9007199254740992.0</NUM></EQ></SET>"
        "<SET path='c'><EQ><NUM>-0.0</NUM><NUM>0.0</NUM></EQ></SET>"
        "<SET path='d'><GT><NUM>2.5</NUM><NUM>2</NUM></GT></SET>"
        "<SET path='e'><LE><NUM>2</NUM><NUM>2.0</NUM></LE></SET>"
    )
    t.eq("text coerces to float for EQ", val(d, "a"), "true")
    t.eq("exact int float EQ", val(d, "b"), "false")
    t.eq("negative zero equals zero", val(d, "c"), "true")
    t.eq("mixed ordering gt", val(d, "d"), "true")
    t.eq("mixed ordering le", val(d, "e"), "true")

    t.check("int arithmetic stays int", val(run(
        "<SET path='x'><ADD><TEXT>2</TEXT><TEXT>4</TEXT></ADD></SET>"
    ), "x") == "6")
    t.check("div rejects float", fails(
        "<SET path='x'><DIV><NUM>5.0</NUM><NUM>2</NUM></DIV></SET>", "type"
    ))
    t.check("mod rejects float", fails(
        "<SET path='x'><MOD><NUM>5</NUM><NUM>2.0</NUM></MOD></SET>", "type"
    ))
    t.check("for rejects float bound", fails(
        "<FOR var='i'><FROM><NUM>1.0</NUM></FROM><TO><NUM>3</NUM></TO><BODY><HALT/></BODY></FOR>", "type"
    ))
    t.check("float condition rejected", fails(
        "<IF><NUM>1.5</NUM><THEN><HALT/></THEN></IF>", "type"
    ))
    t.check("quot zero rejected", fails(
        "<SET path='x'><QUOT><NUM>0.0</NUM><NUM>0.0</NUM></QUOT></SET>", "arith"
    ))
    t.check("quot nan rejected", fails(
        "<SET path='x'><QUOT><NUM>0</NUM><NUM>0</NUM></QUOT></SET>", "arith"
    ))
    t.check("quot overflow rejected", fails(
        "<SET path='x'><QUOT><NUM>1e308</NUM><NUM>1e-308</NUM></QUOT></SET>", "arith"
    ))
    t.check("float add overflow rejected", fails(
        "<SET path='x'><ADD><NUM>1e308</NUM><NUM>1e308</NUM></ADD></SET>", "arith"
    ))
    t.check("float mul overflow rejected", fails(
        "<SET path='x'><MUL><NUM>1e308</NUM><NUM>10</NUM></MUL></SET>", "arith"
    ))
    t.check("conversion overflow rejected", fails(
        "<SET path='x'><FLOOR><TO_FLOAT><NUM>9223372036854775807</NUM></TO_FLOAT></FLOOR></SET>", "arith"
    ))

    t.check("bad float nan", load_fails(
        "<SET path='x'><NUM>nan</NUM></SET>", "invalid NUM"
    ))
    t.check("bad float inf", load_fails(
        "<SET path='x'><NUM>inf</NUM></SET>", "invalid NUM"
    ))
    t.check("bad float separator", load_fails(
        "<SET path='x'><NUM>1_0</NUM></SET>", "invalid NUM"
    ))
    t.check("bad float locale", load_fails(
        "<SET path='x'><NUM>1,5</NUM></SET>", "invalid NUM"
    ))
    t.check("bad float bare exponent", load_fails(
        "<SET path='x'><NUM>1e</NUM></SET>", "invalid NUM"
    ))
    t.check("bad float hex", load_fails(
        "<SET path='x'><NUM>0x1p3</NUM></SET>", "invalid NUM"
    ))


def test_float_property(mut t: Tally) raises:
    print("float property")
    var r = FloatRng(0x9E3779B97F4A7C15)
    var report = String("ok")
    var checked = 0
    for i in range(1000):
        var bits = r.next()
        var f = bitcast[DType.float64](bits)
        if not isfinite(f):
            continue
        var text = canonical_float(f)
        if text != String(f):
            report = String("canonical mismatch at " + String(i) + ": " + text + " != " + String(f))
            break
        var n = parse_number(text)
        if n.kind != KIND_FLOAT:
            report = String("kind mismatch at " + String(i) + ": " + text)
            break
        var again = canonical_float(n.float_value)
        if again != text:
            report = String("round trip mismatch at " + String(i) + ": " + text + " -> " + again)
            break
        checked += 1
    t.eq("float random roundtrip", report, "ok")
    t.check("float random samples", checked >= 990)


def test_comparison(mut t: Tally) raises:
    print("comparison and logic")
    var d = run(
        "<SET path='a'><EQ><TEXT>hi</TEXT><TEXT>hi</TEXT></EQ></SET>"
        "<SET path='b'><EQ><TEXT>007</TEXT><TEXT>7</TEXT></EQ></SET>"
        "<SET path='c'><EQ><TEXT>05</TEXT><NUM>5</NUM></EQ></SET>"
        "<SET path='d'><EQ><TEXT>true</TEXT><TEXT>true</TEXT></EQ></SET>"
        "<SET path='e'><NE><TEXT>true</TEXT><TEXT>false</TEXT></NE></SET>"
        "<SET path='f'><GT><NUM>3</NUM><NUM>2</NUM></GT></SET>"
        "<SET path='g'><AND><GT><NUM>1</NUM><NUM>0</NUM></GT><LT><NUM>1</NUM><NUM>9</NUM></LT></AND></SET>"
        "<SET path='h'><NOT><GT><NUM>0</NUM><NUM>1</NUM></GT></NOT></SET>"
    )
    t.eq("text equal", val(d, "a"), "true")
    t.eq("007 is not 7 as text", val(d, "b"), "false")
    t.eq("text/int coercion", val(d, "c"), "true")
    t.eq("bool equal", val(d, "d"), "true")
    t.eq("bool not equal", val(d, "e"), "true")
    t.eq("gt", val(d, "f"), "true")
    t.eq("and", val(d, "g"), "true")
    t.eq("not", val(d, "h"), "true")
    t.check("bool is not an int", fails("<SET path='x'><EQ><TEXT>true</TEXT><NUM>1</NUM></EQ></SET>", "type"))
    t.eq("and short-circuit value", val(run(
        "<SET path='s'><AND><LT><NUM>2</NUM><NUM>1</NUM></LT>"
        "<GT><DIV><NUM>1</NUM><NUM>0</NUM></DIV><NUM>0</NUM></GT></AND></SET>"
    ), "s"), "false")
    t.check("non-boolean condition", fails("<IF><NUM>1</NUM><THEN><HALT/></THEN></IF>", "type"))


def test_paths(mut t: Tally) raises:
    print("paths")
    var d = run(
        "<SET path='a'><NUM>1</NUM></SET>"
        "<SET path='a[2]'><NUM>2</NUM></SET>"
        "<SET path='a[3]'><NUM>3</NUM></SET>"
        "<SET path='a[2]/b'><TEXT>mid</TEXT></SET>",
        "",
        "<data><a>old</a><a/></data>",
    )
    t.eq("indexed read 1", val(d, "a"), "1")
    t.eq("indexed read 2", val(d, "a[2]/b"), "mid")
    t.eq("indexed append", val(d, "a[3]"), "3")
    t.check("index beyond next raises path", fails(
        "<SET path='a[9]'><NUM>1</NUM></SET>", "path", "", "<data><a/></data>"
    ))
    var dyn = run(
        "<SET path='item[i]'><TEXT>X</TEXT></SET>",
        "",
        "<data><i>2</i><item>a</item><item>b</item></data>",
    )
    t.eq("dynamic index write", val(dyn, "item[2]"), "X")
    var nested = run(
        "<SET path='matrix[i]/cell[j]'><TEXT>Z</TEXT></SET>",
        "",
        "<data><i>1</i><j>2</j><matrix><cell>a</cell><cell>b</cell></matrix></data>",
    )
    t.eq("nested dynamic index write", val(nested, "matrix[1]/cell[2]"), "Z")


def test_control(mut t: Tally) raises:
    print("statements")
    var body = (
        "<IF><GT><GET path='n'/><NUM>5</NUM></GT>"
        "<THEN><SET path='r'><TEXT>big</TEXT></SET></THEN>"
        "<ELSE><SET path='r'><TEXT>small</TEXT></SET></ELSE></IF>"
    )
    t.eq("then branch", val(run(body, "", "<data><n>9</n></data>"), "r"), "big")
    t.eq("else branch", val(run(body, "", "<data><n>1</n></data>"), "r"), "small")
    var d = run(
        "<SET path='n'><NUM>0</NUM></SET>"
        "<WHILE><LT><GET path='n'/><NUM>10</NUM></LT><BODY>"
        "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET></BODY></WHILE>"
    )
    t.eq("while counts", val(d, "n"), "10")
    d = run(
        "<FOR var='i'><FROM><NUM>22</NUM></FROM><TO><NUM>100</NUM></TO><BODY>"
        "<IF><EQ><MOD><GET path='i'/><NUM>7</NUM></MOD><NUM>0</NUM></EQ>"
        "<THEN><SET path='found'><GET path='i'/></SET><BREAK/></THEN></IF>"
        "</BODY></FOR>"
    )
    t.eq("break unwinds nested THEN", val(d, "found"), "28")
    d = run(
        "<SET path='out'><TEXT></TEXT></SET>"
        "<FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>5</NUM></TO><BODY>"
        "<IF><EQ><MOD><GET path='i'/><NUM>2</NUM></MOD><NUM>0</NUM></EQ>"
        "<THEN><CONTINUE/></THEN></IF>"
        "<SET path='out'><CONCAT><GET path='out'/><GET path='i'/></CONCAT></SET>"
        "</BODY></FOR>"
    )
    t.eq("continue skips body", val(d, "out"), "135")
    d = run(
        "<SET path='a'><NUM>1</NUM></SET><HALT/><SET path='b'><NUM>2</NUM></SET>"
    )
    t.eq("halt before", val(d, "a"), "1")
    t.eq("halt stops after", val(d, "b"), "<missing>")
    t.eq(
        "two outputs",
        run_out(
            "<PRINT><TEXT>a</TEXT></PRINT>"
            "<PRINT><CONCAT><TEXT>x=</TEXT><NUM>4</NUM><TEXT>!</TEXT></CONCAT></PRINT>"
        ),
        "ax=4!",
    )
    d = run(
        "<SEQ><SET path='a'><NUM>1</NUM></SET><SET path='b'><NUM>2</NUM></SET></SEQ>"
    )
    t.eq("seq a", val(d, "a"), "1")
    t.eq("seq b", val(d, "b"), "2")


def test_rules(mut t: Tally) raises:
    print("rules")
    var r = rules(
        "<xrule name='is_big' params='n'>"
        "<RETURN><GT><GET path='n'/><NUM>100</NUM></GT></RETURN></xrule>"
    )
    var d = run(
        "<SET path='total'><NUM>120</NUM></SET>"
        "<CALL rule='is_big' into='big'><ARG name='n'><GET path='total'/></ARG></CALL>",
        r,
    )
    t.eq("call returns into", val(d, "big"), "true")
    var no_ret = rules("<xrule name='empty' params=''/>")
    d = run("<CALL rule='empty' into='r'/>", no_ret)
    t.eq("fall off rule does not clobber caller", val(d, "r"), "<missing>")
    var halt_rule = rules("<xrule name='stop' params=''><HALT/></xrule>")
    d = run(
        "<CALL rule='stop'/><SET path='after'><NUM>1</NUM></SET>", halt_rule
    )
    t.eq("halt inside call ends machine", val(d, "after"), "<missing>")
    var arg_err = error_of(
        "<CALL rule='is_big'><ARG name='wrong'><NUM>1</NUM></ARG></CALL>", r
    )
    t.check("wrong arg set is static", "static" in arg_err)


def test_machine(mut t: Tally) raises:
    print("machine")
    var m = machine(
        "<SET path='n'><NUM>0</NUM></SET>"
        "<WHILE><LT><GET path='n'/><NUM>3</NUM></LT><BODY>"
        "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET></BODY></WHILE>"
    )
    m.run()
    t.eq("run result", val(m.data(), "n"), "3")
    var returned = machine("<RETURN><NUM>7</NUM></RETURN>")
    returned.run()
    t.eq("top-level return result", returned.result().canonical(), "7")
    t.check("top-level return is done", returned.status == STATUS_DONE)
    t.eq(
        "budget fault",
        fault_code_of(
            "<WHILE><GT><NUM>1</NUM><NUM>0</NUM></GT><BODY><SEQ/></BODY></WHILE>",
            max_steps=20,
        ),
        "budget",
    )
    var suspended = machine(
        "<WHILE><GT><NUM>1</NUM><NUM>0</NUM></GT><BODY><SEQ/></BODY></WHILE>",
        max_steps=20,
    )
    suspended.run()
    t.check(
        "budget suspends",
        suspended.status == STATUS_SUSPENDED and suspended.fault_code() == "budget",
    )
    var fm = machine(
        "<SET path='a'><NUM>1</NUM></SET>"
        "<SET path='b'><GET path='missing'/></SET>"
    )
    fm.run()
    t.eq("first step committed before fault", val(fm.data(), "a"), "1")
    t.eq("faulting step did not write", val(fm.data(), "b"), "<missing>")
    t.eq("fault code is path", fm.fault_code(), "path")
    var again = run("<SET path='x'><NUM>7</NUM></SET>")
    var again2 = run("<SET path='x'><NUM>7</NUM></SET>")
    t.check("determinism", again == again2)


def test_fault_codes(mut t: Tally) raises:
    print("fault codes")
    t.eq(
        "arith fault code",
        fault_code_of("<SET path='x'><DIV><NUM>1</NUM><NUM>0</NUM></DIV></SET>"),
        "arith",
    )
    t.eq(
        "type fault code",
        fault_code_of("<SET path='x'><ADD><TEXT>abc</TEXT><NUM>1</NUM></ADD></SET>"),
        "type",
    )
    t.eq(
        "path fault code",
        fault_code_of("<SET path='x'><GET path='missing'/></SET>"),
        "path",
    )
    t.eq("static fault code", fault_code_of("<FROB/>"), "static")


def test_invoke_static(mut t: Tally) raises:
    print("invoke static")
    var body = (
        "<INVOKE_STATIC name='Echo' into='result'>"
        "<TEXT>&lt;p&gt;hi&lt;/p&gt;</TEXT></INVOKE_STATIC>"
    )
    var table = InvokableTable(native_spec[Echo]())
    var m = invoke_machine(body, "<data/>", table)
    m.run()
    t.check("INVOKE_STATIC reaches effect", m.status == STATUS_EFFECT)
    var request = m.pending_effect.value().payload.copy()
    t.eq("invoke effect tag", x_tag(request), "invoke")
    t.eq("invoke effect carries integer id", x_attr(request, "id", ""), "0")
    t.eq("invoke effect carries $in", x_tag(x_child(request, 0)), "in")
    m.resume_effect(EffectResult.from_value(Value.from_text("<result>ok</result>")))
    m.run()
    t.eq("invoke result written to into", val(m.data(), "result"), "<result>ok</result>")

    var unknown = False
    try:
        _ = invoke_machine(
            "<INVOKE_STATIC name='Nope' into='result'><TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>",
            "<data/>",
            table,
        )
    except e:
        unknown = "static" in String(e)
    t.check("unknown invokable fails static", unknown)

    var denied = False
    try:
        _ = invoke_machine(body, "<data/>", InvokableTable(native_spec[Writer]()), capability_policy("pure"))
    except e:
        denied = "static" in String(e)
    t.check("undeclared capability fails static", denied)

    var bad = invoke_machine(
        "<INVOKE_STATIC name='Echo' into='result'><TEXT>not xml</TEXT></INVOKE_STATIC>",
        "<data/>",
        table,
    )
    bad.run()
    t.eq("malformed payload is a type fault", bad.fault_code(), "type")
    t.eq("malformed payload leaves data untouched", bad.data().toString(), "<data/>")


def test_attribute_paths(mut t: Tally) raises:
    var read_attr = run(
        "<SET path='a'><GET path='x/@a'/></SET>"
        "<SET path='b'><EXISTS path='x/@b'/></SET>",
        "",
        "<data><x a='42'/></data>",
    )
    t.eq("attribute path read", val(read_attr, "a"), "42")
    t.eq("attribute path exists", val(read_attr, "b"), "false")


def test_char_and_data_text(mut t: Tally) raises:
    var spaced = run(
        "<SET path='sp'><CHAR code='32'/></SET>"
        + "<SET path='nl'><CONCAT><TEXT>a</TEXT><CHAR code='10'/><TEXT>b</TEXT></CONCAT></SET>"
    )
    t.eq("char space", val(spaced, "sp"), " ")
    t.eq("char newline roundtrip", val(spaced, "nl"), "a\nb")
    t.eq("char unicode", val(run("<SET path='c'><CHAR code='233'/></SET>"), "c"), "é")
    t.check("char rejects zero", fails("<SET path='c'><CHAR code='0'/></SET>", "invalid CHAR code"))
    t.check("char rejects surrogate", fails("<SET path='c'><CHAR code='55296'/></SET>", "invalid CHAR code"))

    var text = "<data> \n <x>  </x>\t</data>"
    var d = parse_data_xml(text)
    t.eq("data keeps whitespace", d.toString(), text)


def test_authoring_fixes(mut t: Tally) raises:
    var defaulted = run(
        "<SET path='n'><COUNT path='missing' default='7'/></SET>"
        + "<SET path='is_int'><EQ><COUNT path='missing' default='7'/><NUM>7</NUM></EQ></SET>",
        "",
        "<data><empty/></data>",
    )
    t.eq("count missing default", val(defaulted, "n"), "7")
    t.eq("count default is int", val(defaulted, "is_int"), "true")
    t.eq("count empty path", val(run("<SET path='n'><COUNT path='empty'/></SET>", "", "<data><empty/></data>"), "n"), "0")

    var renamed = run(
        "<COPY from='src/item' to='dst' as='renamed'/>",
        "",
        "<data><src><item><name>A</name></item></src></data>",
    )
    t.eq("copy as root tag", val(renamed, "dst/renamed/name"), "A")


def test_u2_data_ops(mut t: Tally) raises:
    var items = "<data><items><item>1</item><item>2</item><item>3</item></items></data>"
    var counted = run("<SET path='n'><COUNT path='items'/></SET>", "", items)
    t.eq("count element children", val(counted, "n"), "3")

    var summed = run(
        "<SET path='total'><NUM>0</NUM></SET>"
        + "<FOREACH var='n' path='items'><BODY><SET path='total'>"
        + "<ADD><GET path='total'/><GET path='n'/></ADD>"
        + "</SET></BODY></FOREACH>",
        "",
        items,
    )
    t.eq("foreach sum", val(summed, "total"), "6")
    t.eq("foreach final binding", val(summed, "n"), "3")

    var snapshotted = run(
        "<SET path='total'><NUM>0</NUM></SET>"
        + "<FOREACH var='n' path='items'><BODY>"
        + "<SET path='total'><ADD><GET path='total'/><GET path='n'/></ADD></SET>"
        + "<REMOVE path='items/item[1]'/>"
        + "</BODY></FOREACH>",
        "",
        items,
    )
    t.eq("foreach snapshot sum", val(snapshotted, "total"), "6")
    var source_items = get_path(snapshotted, "items")
    if source_items:
        t.eq("foreach snapshot is detached", String(len(source_items.value())), "0")
    else:
        t.check("foreach snapshot is detached", False)

    var looped = run(
        "<SET path='out'><TEXT></TEXT></SET>"
        + "<FOREACH var='n' path='items'><BODY>"
        + "<IF><EQ><GET path='n'/><NUM>2</NUM></EQ><THEN><CONTINUE/></THEN></IF>"
        + "<IF><EQ><GET path='n'/><NUM>3</NUM></EQ><THEN><BREAK/></THEN></IF>"
        + "<SET path='out'><CONCAT><GET path='out'/><GET path='n'/></CONCAT></SET>"
        + "</BODY></FOREACH>",
        "",
        items,
    )
    t.eq("foreach loop control", val(looped, "out"), "1")

    var copied = run(
        "<COPY from='src/item' to='dst'/>"
        + "<SET path='src/item/name'><TEXT>B</TEXT></SET>",
        "",
        "<data><src><item><name>A</name></item></src></data>",
    )
    t.eq("copy deep clone", val(copied, "dst/item/name"), "A")

    var appended = run(
        "<APPEND path='list' tag='item'><TEXT>x</TEXT></APPEND>",
        "",
        "<data><list/></data>",
    )
    t.eq("append child", val(appended, "list/item"), "x")

    var removed = run("<REMOVE path='items/item[2]'/>", "", items)
    var remaining = get_path(removed, "items")
    if remaining:
        t.eq("remove child", String(len(remaining.value())), "2")
    else:
        t.check("remove child", False)

    t.check("count missing path faults", fails(
        "<SET path='n'><COUNT path='missing'/></SET>", "path: undefined path"
    ))


def test_string_ops(mut t: Tally) raises:
    t.eq(
        "len counts codepoints",
        val(run("<SET path='n'><LEN><TEXT>héllo</TEXT></LEN></SET>"), "n"),
        "5",
    )
    t.eq(
        "substr uses codepoints",
        val(
            run(
                "<SET path='s'><SUBSTR><TEXT>héllo</TEXT><NUM>2</NUM>"
                + "<NUM>3</NUM></SUBSTR></SET>"
            ),
            "s",
        ),
        "éll",
    )
    t.eq(
        "contains",
        val(run("<SET path='b'><CONTAINS><TEXT>hello</TEXT><TEXT>ell</TEXT></CONTAINS></SET>"), "b"),
        "true",
    )
    t.eq(
        "starts with",
        val(run("<SET path='b'><STARTS_WITH><TEXT>hello</TEXT><TEXT>he</TEXT></STARTS_WITH></SET>"), "b"),
        "true",
    )
    t.eq(
        "ends with",
        val(run("<SET path='b'><ENDS_WITH><TEXT>hello</TEXT><TEXT>lo</TEXT></ENDS_WITH></SET>"), "b"),
        "true",
    )
    t.eq(
        "upper",
        val(run("<SET path='s'><UPPER><TEXT>mIxEd</TEXT></UPPER></SET>"), "s"),
        "MIXED",
    )
    t.eq(
        "lower",
        val(run("<SET path='s'><LOWER><TEXT>MiXeD</TEXT></LOWER></SET>"), "s"),
        "mixed",
    )
    t.eq(
        "trim",
        val(run("<SET path='s'><TRIM><TEXT>  hi  </TEXT></TRIM></SET>"), "s"),
        "hi",
    )
    t.eq(
        "replace",
        val(
            run(
                "<SET path='s'><REPLACE><TEXT>a-b-c</TEXT><TEXT>-</TEXT>"
                + "<TEXT>_</TEXT></REPLACE></SET>"
            ),
            "s",
        ),
        "a_b_c",
    )
    t.eq(
        "index of",
        val(
            run(
                "<SET path='n'><INDEX_OF><TEXT>aébc</TEXT><TEXT>b</TEXT>"
                + "</INDEX_OF></SET>"
            ),
            "n",
        ),
        "3",
    )
    t.eq(
        "index of missing",
        val(
            run(
                "<SET path='n'><INDEX_OF><TEXT>abc</TEXT><TEXT>z</TEXT>"
                + "</INDEX_OF></SET>"
            ),
            "n",
        ),
        "0",
    )
    t.eq(
        "join",
        val(
            run(
                "<SET path='s'><JOIN path='fields' sep='-'/></SET>",
                "",
                "<data><fields><field>a</field><field>b</field></fields></data>",
            ),
            "s",
        ),
        "a-b",
    )
    var split = run("<SPLIT sep=',' into='parts'><TEXT>a,b,c</TEXT></SPLIT>")
    t.eq("split first", val(split, "parts/item[1]"), "a")
    t.eq("split third", val(split, "parts/item[3]"), "c")

    var tagged = run("<SPLIT sep=',' tag='part' into='parts'><TEXT>a,b,c</TEXT></SPLIT>")
    t.eq("split tag", val(tagged, "parts/part[2]"), "b")

    var expr_sep = run(
        "<SET path='sep'><TEXT>|</TEXT></SET>"
        "<SPLIT into='parts' tag='item'><SEP><GET path='sep'/></SEP><TEXT>a|b|c</TEXT></SPLIT>"
    )
    t.eq("split expression separator", val(expr_sep, "parts/item[3]"), "c")
    t.check(
        "split rejects empty expression separator",
        "empty split separator" in error_of(
            "<SPLIT into='parts'><SEP><TEXT></TEXT></SEP><TEXT>a,b</TEXT></SPLIT>"
        ),
    )


def test_fault_control(mut t: Tally) raises:
    var normal_finally = run(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><SET path='log'><CONCAT><GET path='log'/>"
        + "<TEXT>body</TEXT></CONCAT></SET></BODY>"
        + "<FINALLY><SET path='log'><CONCAT><GET path='log'/>"
        + "<TEXT>finally</TEXT></CONCAT></SET></FINALLY></TRY>"
    )
    t.eq("finally after body", val(normal_finally, "log"), "bodyfinally")

    var catch_finally = run(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL></BODY>"
        + "<CATCH code='user'><SET path='log'><CONCAT><GET path='log'/>"
        + "<TEXT>catch</TEXT></CONCAT></SET></CATCH>"
        + "<FINALLY><SET path='log'><CONCAT><GET path='log'/>"
        + "<TEXT>finally</TEXT></CONCAT></SET></FINALLY></TRY>"
    )
    t.eq("finally after catch", val(catch_finally, "log"), "catchfinally")

    var uncaught = machine(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><FAIL><TEXT>path</TEXT><TEXT>nope</TEXT></FAIL></BODY>"
        + "<FINALLY><SET path='log'><CONCAT><GET path='log'/>"
        + "<TEXT>finally</TEXT></CONCAT></SET></FINALLY></TRY>"
    )
    uncaught.run()
    t.eq("uncaught fault code", uncaught.fault_code(), "path")
    t.eq("finally after uncaught fault", val(uncaught.data(), "log"), "finally")

    var subcoded = run(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><FAIL><TEXT>native</TEXT>"
        + "<TEXT>transient: db busy</TEXT></FAIL></BODY>"
        + "<CATCH code='native' subcode='transient'><SET path='log'>"
        + "<TEXT>caught</TEXT></SET></CATCH></TRY>"
    )
    t.eq("catch matches subcode", val(subcoded, "log"), "caught")
    var wrong_subcode = machine(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><FAIL><TEXT>native</TEXT>"
        + "<TEXT>transient: db busy</TEXT></FAIL></BODY>"
        + "<CATCH code='native' subcode='conflict'><SET path='log'>"
        + "<TEXT>caught</TEXT></SET></CATCH></TRY>"
    )
    wrong_subcode.run()
    t.eq("catch rejects other subcode", wrong_subcode.fault_code(), "native")
    t.eq("subcode is structured", wrong_subcode.fault.subcode, "transient")
    t.eq("subcode message is stripped", wrong_subcode.fault.message, "db busy")


def main() raises:
    print("mxlang language conformance (target)")
    var t = Tally()
    test_values(t)
    test_floats(t)
    test_float_property(t)
    test_comparison(t)
    test_paths(t)
    test_control(t)
    test_rules(t)
    test_machine(t)
    test_fault_codes(t)
    test_invoke_static(t)
    test_attribute_paths(t)
    test_char_and_data_text(t)
    test_authoring_fixes(t)
    test_u2_data_ops(t)
    test_string_ops(t)
    test_fault_control(t)
    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_language failed")
