from std.collections import Dict, List
from std.memory import bitcast
from std.math import isfinite

from mxtree import XMLform
from mxlang import (
    CAP_ALL,
    CAP_IPC,
    CAP_PURE,
    CAP_READ,
    CAP_WRITE,
    DIRECTIVE_STAY,
    DIRECTIVE_YIELD,
    EFFECT_PART_TREE,
    EFFECT_PART_VALUE,
    EffectPart,
    Fault,
    Invokable,
    InvokableTable,
    KIND_FLOAT,
    SIG_NEXT,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
    Machine,
    MachineCtx,
    MachineLimits,
    NativeCtx,
    EffectResult,
    Control,
    effect_result_from_out,
    Value,
    as_optional,
    builtin_registry,
    canonical_float,
    fail,
    fault_code,
    FsExists,
    FsRead,
    FsWrite,
    JsonParse,
    JsonStringify,
    data_limits,
    invokable_table,
    parse_data_xml,
    parse_number,
    set_path,
    status_allows,
    validate,
    get_path,
    parse_json,
    stringify_json,
    x_tag,
    x_attr,
    x_text,
    x_child,
    x_count,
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


def wf(body: String) -> String:
    return "<workflow>" + body + "</workflow>"


struct Echo(Invokable):
    comptime NAME: StaticString = "Echo"
    comptime CAPS: Int = CAP_PURE
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        _ = output.setText(input.toString())


struct Boom(Invokable):
    comptime NAME: StaticString = "Boom"
    comptime CAPS: Int = CAP_PURE
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = input
        _ = output
        _ = ctx
        raise Error("boom")


struct Mutate(Invokable):
    comptime NAME: StaticString = "Mutate"
    comptime CAPS: Int = CAP_PURE
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        _ = input.setAttribute("touched", "yes")
        _ = output.setText(XMLform("mutated").toString())


struct Writer(Invokable):
    comptime NAME: StaticString = "Writer"
    comptime CAPS: Int = CAP_WRITE
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        _ = output.setText(input.toString())


def invoke_native(table: InvokableTable, tool: Int, input: XMLform, ctx: NativeCtx) raises -> EffectResult:
    var output = XMLform("out")
    table.invoke(tool, input, output, ctx.copy())
    return effect_result_from_out(output)


def log_stmt(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var value = ctx.eval(x_child(node, 0))
    var text = "log:" + value.canonical()
    ctx.output.append(text)
    ctx.output_bytes += text.byte_length()
    if ctx.output_bytes > ctx.limits.max_output_bytes:
        fail("limit", "output limit exceeded", as_optional(node), ctx.steps)
    return Control(SIG_NEXT)


def rules(body: String = "") -> String:
    return "<xrules>" + body + "</xrules>"


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def machine(
    body: String,
    rules_xml: String = "<xrules/>",
    data_xml: String = "<data/>",
) raises -> Machine:
    return Machine(
        XMLform.parse(wf(body)),
        XMLform.parse(data_xml),
        XMLform.parse(rules_xml),
    )


def invoke_machine(
    body: String,
    data_xml: String = "<data/>",
    table: InvokableTable = InvokableTable(),
    allowed_caps: Int = CAP_ALL,
    limits: MachineLimits = MachineLimits(),
) raises -> Machine:
    var registry = builtin_registry(table.copy(), allowed_caps)
    return Machine(
        XMLform.parse(wf(body)),
        XMLform.parse(data_xml),
        None,
        limits,
        registry^,
    )


def run(
    body: String,
    rules_xml: String = "<xrules/>",
    data_xml: String = "<data/>",
) raises -> XMLform:
    var data = XMLform.parse(data_xml)
    var m = Machine(XMLform.parse(wf(body)), data, XMLform.parse(rules_xml))
    m.run()
    return data^


def run_out(body: String) raises -> List[String]:
    var m = machine(body)
    m.run()
    return m.output.copy()


def error_of(
    body: String,
    rules_xml: String = "<xrules/>",
    data_xml: String = "<data/>",
    max_steps: Int = 100000,
) raises -> String:
    try:
        var m = machine(body, rules_xml, data_xml)
        m.run(max_steps)
        if m.fault.code.byte_length() > 0:
            return m.fault.message.copy()
    except e:
        return String(e)
    return String("")


def fault_code_of(
    body: String,
    rules_xml: String = "<xrules/>",
    data_xml: String = "<data/>",
    max_steps: Int = 100000,
) raises -> String:
    try:
        var m = machine(body, rules_xml, data_xml)
        m.run(max_steps)
        return m.fault.code.copy()
    except e:
        return fault_code(String(e))


def fails(
    body: String,
    needle: String,
    rules_xml: String = "<xrules/>",
    data_xml: String = "<data/>",
) raises -> Bool:
    var err = error_of(body, rules_xml, data_xml)
    return needle in err


def validate_fails(body: String, needle: String) raises -> Bool:
    try:
        validate(XMLform.parse(wf(body)))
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
    d = run("<SET path='e'><EXISTS path='a'/></SET><SET path='f'><EXISTS path='a/b'/></SET>", "<xrules/>", "<data><a/></data>")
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

    t.check("bad float nan", validate_fails(
        "<SET path='x'><NUM>nan</NUM></SET>", "valid number"
    ))
    t.check("bad float inf", validate_fails(
        "<SET path='x'><NUM>inf</NUM></SET>", "valid number"
    ))
    t.check("bad float separator", validate_fails(
        "<SET path='x'><NUM>1_0</NUM></SET>", "valid number"
    ))
    t.check("bad float locale", validate_fails(
        "<SET path='x'><NUM>1,5</NUM></SET>", "valid number"
    ))
    t.check("bad float bare exponent", validate_fails(
        "<SET path='x'><NUM>1e</NUM></SET>", "valid number"
    ))
    t.check("bad float hex", validate_fails(
        "<SET path='x'><NUM>0x1p3</NUM></SET>", "valid number"
    ))
    t.check("quot arity", validate_fails(
        "<SET path='x'><QUOT><NUM>1</NUM></QUOT></SET>", "needs at least 2"
    ))
    t.check("to float arity", validate_fails(
        "<SET path='x'><TO_FLOAT/></SET>", "needs at least 1"
    ))

    var fm = machine("<SEND to='b@n' type='note'><NUM>2.5</NUM></SEND>")
    _ = fm.step()
    t.eq("send payload uses canonical float", x_text(x_child(fm.pending_effect.value().request, 0)), "2.5")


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
        "<SET path='a[2]/b'><TEXT>mid</TEXT></SET>"
    , "<xrules/>", "<data><a>old</a><a/></data>")
    t.eq("indexed read 1", val(d, "a"), "1")
    t.eq("indexed read 2", val(d, "a[2]/b"), "mid")
    t.eq("indexed append", val(d, "a[3]"), "3")
    t.check("index beyond next raises path", fails("<SET path='a[9]'><NUM>1</NUM></SET>", "path", "<xrules/>", "<data><a/></data>"))
    t.check("dot rejected", validate_fails("<SET path='.'><NUM>1</NUM></SET>", "static"))
    t.check("parent rejected", validate_fails("<SET path='../x'><NUM>1</NUM></SET>", "static"))
    t.check("descendant rejected", validate_fails("<SET path='a//b'><NUM>1</NUM></SET>", "static"))
    t.check("predicate rejected", validate_fails("<SET path='a[@k]'><NUM>1</NUM></SET>", "static"))
    var dyn = run(
        "<SET path='item[i]'><TEXT>X</TEXT></SET>",
        "<xrules/>",
        "<data><i>2</i><item>a</item><item>b</item></data>",
    )
    t.eq("dynamic index write", val(dyn, "item[2]"), "X")
    var nested = run(
        "<SET path='matrix[i]/cell[j]'><TEXT>Z</TEXT></SET>",
        "<xrules/>",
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
    t.eq("then branch", val(run(body, "<xrules/>", "<data><n>9</n></data>"), "r"), "big")
    t.eq("else branch", val(run(body, "<xrules/>", "<data><n>1</n></data>"), "r"), "small")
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
    var out = run_out(
        "<PRINT><TEXT>a</TEXT></PRINT>"
        "<PRINT><CONCAT><TEXT>x=</TEXT><NUM>4</NUM><TEXT>!</TEXT></CONCAT></PRINT>"
    )
    t.check("two outputs", len(out) == 2)
    t.eq("concat output", out[1], "x=4!")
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
    t.check("callee cannot see caller data", fails(
        "<CALL rule='peek' into='r'/>",
        "path",
        rules("<xrule name='peek' params=''><RETURN><GET path='secret'/></RETURN></xrule>"),
        "<data><secret>42</secret></data>",
    ))
    var depth_err = error_of(
        "<CALL rule='rec'/>",
        rules("<xrule name='rec' params=''><CALL rule='rec'/></xrule>"),
        "<data/>",
        200,
    )
    t.check("depth fault", "depth" in depth_err)
    var arg_err = error_of(
        "<CALL rule='is_big'><ARG name='wrong'><NUM>1</NUM></ARG></CALL>", r
    )
    t.check("wrong arg set is static", "static" in arg_err)
    var tree_rule = rules(
        "<xrule name='first_item' params=''>"
        "<RETURN><GET path='$in/item'/></RETURN></xrule>"
    )
    d = run(
        "<CALL rule='first_item' in='tree' into='got'/>",
        tree_rule,
        "<data><tree><item>ok</item></tree></data>",
    )
    t.eq("CALL in passes subtree", val(d, "got"), "ok")
    var tree_path_err = error_of(
        "<CALL rule='first_item' in='missing' into='got'/>",
        tree_rule,
        "<data><tree><item>ok</item></tree></data>",
    )
    t.check("CALL in resolves path", "path" in tree_path_err)
    var byte_limited = Machine(
        XMLform.parse(wf("<CALL rule='first_item' in='tree' into='got'/>")),
        XMLform.parse("<data><tree><item>toolong</item></tree></data>"),
        XMLform.parse(tree_rule.copy()),
        MachineLimits(max_output_bytes=4),
    )
    var byte_before = byte_limited.data.toString()
    _ = byte_limited.step()
    t.eq("CALL in byte limit faults", byte_limited.fault.code, "limit")
    t.eq("CALL in byte limit leaves data unchanged", byte_limited.data.toString(), byte_before)
    var tree_attr_err = error_of(
        "<CALL rule='first_item' into='got'><ARG name='node' tree='tree'/></CALL>",
        tree_rule,
        "<data><tree><item>ok</item></tree></data>",
    )
    t.check("ARG tree rejected", "static" in tree_attr_err)


def test_validation(mut t: Tally) raises:
    print("validation")
    t.check("lowercase tag rejected", validate_fails("<if><NUM>1</NUM><THEN><HALT/></THEN></if>", "did you mean <IF>?"))
    t.check("pascal case hinted", validate_fails("<Set path='x'><NUM>1</NUM></Set>", "did you mean <SET>?"))
    t.check("latent error blocks execution", validate_fails(
        "<SET path='x'><NUM>1</NUM></SET><FROB/>", "static"
    ))
    var data = XMLform.parse("<data/>")
    try:
        _ = Machine(XMLform.parse(wf("<SET path='x'><NUM>1</NUM></SET><FROB/>")), data)
    except:
        pass
    t.eq("latent error leaves data untouched", val(data, "x"), "<missing>")
    t.check("unknown attribute", validate_fails("<SET path='x' extra='1'><NUM>1</NUM></SET>", "static"))
    t.check("exact arity", validate_fails("<ADD><NUM>1</NUM></ADD>", "static"))
    t.check("expression as statement", validate_fails("<NUM>1</NUM>", "not a statement"))
    t.check("break outside loop", validate_fails("<BREAK/>", "outside a loop"))
    t.check("bare top-level return rejected", validate_fails("<RETURN/>", "needs a value"))
    t.check("bad NUM", validate_fails("<SET path='x'><NUM>abc</NUM></SET>", "static"))
    t.check("SEND needs a target", validate_fails(
        "<SEND type='note'><NUM>1</NUM></SEND>", "needs a to"
    ))
    var corr_valid = True
    try:
        _ = validate(XMLform.parse(wf(
            "<SEND to='b@n' type='note' corr='..'><NUM>1</NUM></SEND>"
        )))
    except:
        corr_valid = False
    t.check("SEND accepts literal corr", corr_valid)
    t.check("REPLY rejected", validate_fails(
        "<REPLY type='pong'><TEXT>x</TEXT></REPLY>", "unknown"
    ))
    t.check("SEND into rejected", validate_fails(
        "<SEND to='b@n' type='note' into='r'><NUM>1</NUM></SEND>", "unknown"
    ))
    t.check("duplicate ids rejected", validate_fails(
        "<SET id='a' path='x'><NUM>1</NUM></SET>"
        "<SET id='a' path='y'><NUM>2</NUM></SET>",
        "duplicate statement id",
    ))
    var bad_version = False
    try:
        validate(XMLform.parse(
            "<workflow version='0'><SET path='x'><NUM>1</NUM></SET></workflow>"
        ))
    except:
        bad_version = True
    t.check("non-positive version rejected", bad_version)
    var literal = XMLform.parse(wf("<LITERAL><if/><then/></LITERAL>"))
    var literal_ok = True
    try:
        validate(literal)
    except:
        literal_ok = False
    t.check("LITERAL content is inert", literal_ok)


def test_machine(mut t: Tally) raises:
    print("machine")
    var src = wf(
        "<SET path='n'><NUM>0</NUM></SET>"
        "<WHILE><LT><GET path='n'/><NUM>3</NUM></LT><BODY>"
        "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET></BODY></WHILE>"
    )
    var d1 = XMLform.parse("<data/>")
    var m1 = Machine(XMLform.parse(src), d1)
    var guard = 0
    while m1.step().code == DIRECTIVE_STAY:
        guard += 1
        if guard > 1000:
            break
    t.eq("step-by-step result", val(d1, "n"), "3")
    var d2 = XMLform.parse("<data/>")
    var m2 = Machine(XMLform.parse(src), d2)
    m2.run()
    t.eq("run agrees", val(d2, "n"), "3")
    t.check("step count agrees", m1.steps == m2.steps)
    var returned = machine("<RETURN><NUM>7</NUM></RETURN>")
    returned.run()
    t.eq("top-level return result", returned.result.toString(), "<out>7</out>")
    t.check("top-level return is done", returned.status == STATUS_DONE)
    t.check("budget fault", error_of(
        "<WHILE><GT><NUM>1</NUM><NUM>0</NUM></GT><BODY><SEQ/></BODY></WHILE>",
        "<xrules/>", "<data/>", 20,
    ).find("budget") >= 0)
    var suspended = Machine(
        XMLform.parse(wf(
            "<WHILE><GT><NUM>1</NUM><NUM>0</NUM></GT><BODY><SEQ/></BODY></WHILE>"
        )),
        XMLform.parse("<data/>"),
        XMLform.parse("<xrules/>"),
    )
    suspended.run(20)
    t.check(
        "budget suspends",
        suspended.status == STATUS_SUSPENDED and suspended.fault.code == "budget",
    )

    var p = wf(
        "<SET path='a'><NUM>1</NUM></SET>"
        "<SET path='b'><GET path='missing'/></SET>"
    )
    var fault_data = XMLform.parse("<data/>")
    var fm = Machine(XMLform.parse(p), fault_data)
    try:
        fm.run()
    except:
        pass
    t.eq("first step committed before fault", val(fault_data, "a"), "1")
    t.eq("faulting step did not write", val(fault_data, "b"), "<missing>")
    fm.edit(XMLform.parse(wf(
        "<SET path='a'><NUM>1</NUM></SET>"
        "<SET path='b'><NUM>2</NUM></SET>"
    )))
    fm.run()
    t.eq("retry after edit lands", val(fault_data, "b"), "2")

    var effect_data = XMLform.parse("<data/>")
    var em = Machine(XMLform.parse(wf("<SET path='x'><NUM>1</NUM></SET>")), effect_data)
    _ = em.step()
    em.yield_effect(XMLform.parse("<request/>"), "result")
    var state_error = False
    try:
        _ = em.step()
    except e:
        state_error = "state" in String(e)
    t.check("step while pending raises state", state_error)
    em.resume(EffectResult.from_value(Value.from_text("ok")))
    t.eq("resume writes into", val(effect_data, "result"), "ok")
    em.run()

    var fprog = wf(
        "<SET path='last'><NUM>0</NUM></SET>"
        "<FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>3</NUM></TO><BODY>"
        "<SET path='last'><GET path='i'/></SET></BODY></FOR>"
    )
    var fdata = XMLform.parse("<data/>")
    var fmachine = Machine(XMLform.parse(fprog), fdata)
    _ = fmachine.step()
    _ = fmachine.step()
    fmachine.edit(XMLform.parse(wf(
        "<SET path='last'><NUM>0</NUM></SET>"
        "<FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>99</NUM></TO><BODY>"
        "<SET path='last'><GET path='i'/></SET></BODY></FOR>"
    )))
    fmachine.run()
    t.eq("edit re-resolves live frames", val(fdata, "last"), "3")

    var wprog = wf(
        "<SET path='n'><NUM>0</NUM></SET>"
        "<WHILE><LT><GET path='n'/><NUM>3</NUM></LT><BODY>"
        "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET></BODY></WHILE>"
    )
    var wdata = XMLform.parse("<data/>")
    var wm = Machine(XMLform.parse(wprog), wdata)
    for _ in range(4):
        _ = wm.step()
    wm.edit(XMLform.parse(wf(
        "<SET path='n'><NUM>0</NUM></SET>"
        "<WHILE><LT><GET path='n'/><NUM>6</NUM></LT><BODY>"
        "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET></BODY></WHILE>"
    )))
    wm.run()
    t.eq("while condition re-read after edit", val(wdata, "n"), "6")

    var send_data = XMLform.parse("<data/>")
    var send_machine = Machine(XMLform.parse(wf(
        "<SEND to='b@n' type='note'><NUM>7</NUM></SEND>"
        "<SET path='after'><TEXT>ok</TEXT></SET>"
    )), send_data)
    var send_result = send_machine.step()
    t.check("SEND yields an effect", send_result.code == DIRECTIVE_YIELD)
    var request = send_machine.pending_effect.value().request
    t.eq("effect request is a message", x_tag(request), "message")
    t.eq("effect request carries target", x_attr(request, "to", ""), "b@n")
    t.eq("effect request carries type", x_attr(request, "type", ""), "note")
    send_machine.resume(EffectResult.from_value(Value.from_text("")))
    send_machine.run()
    t.eq("machine resumes after SEND", val(send_data, "after"), "ok")

    var scoped = Machine(XMLform.parse(wf(
        "<SET path='$out/sum'><GET path='$in/a'/></SET>"
        "<RETURN from='$out/sum'/>"
    )), XMLform.parse("<data/>"))
    scoped.set_scope(
        XMLform.parse("<in><a>5</a></in>"),
        XMLform.parse("<msg/>"),
    )
    scoped.run()
    t.eq("$in and $out", scoped.result.toString(), "<out>5</out>")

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
    t.eq(
        "depth fault code",
        fault_code_of(
            "<CALL rule='rec'/>",
            rules("<xrule name='rec' params=''><CALL rule='rec'/></xrule>"),
            "<data/>",
            200,
        ),
        "depth",
    )
    t.eq(
        "rule fault code",
        fault_code_of(
            "<decision name='d'><SET path='x'><NUM>1</NUM></SET></decision>"
        ),
        "rule",
    )
    t.eq("static fault code", fault_code_of("<FROB/>"), "static")
    var limit_machine = Machine(
        XMLform.parse(wf("<PRINT><TEXT>xx</TEXT></PRINT>")),
        XMLform.parse("<data/>"),
        None,
        MachineLimits(max_output_bytes=1),
    )
    limit_machine.run()
    t.check(
        "limit fault code",
        limit_machine.status == STATUS_FAULTED
        and limit_machine.fault.code == "limit",
    )
    var state_machine = Machine(
        XMLform.parse(wf(
            "<start name='s'><next node='gone'/></start>"
            "<node name='gone'><SET path='x'><NUM>1</NUM></SET></node>"
        )),
        XMLform.parse("<data/>"),
    )
    _ = state_machine.step()
    try:
        state_machine.edit(XMLform.parse(wf(
            "<start name='s'><SET path='x'><NUM>1</NUM></SET></start>"
        )))
    except:
        pass
    t.eq("state fault code", state_machine.fault.code, "state")
    var suspended_edit_machine = Machine(
        XMLform.parse(wf(
            "<WHILE><GT><NUM>1</NUM><NUM>0</NUM></GT><BODY><SEQ/></BODY></WHILE>"
        )),
        XMLform.parse("<data/>"),
    )
    suspended_edit_machine.run(20)
    try:
        suspended_edit_machine.edit(XMLform.parse(wf("<FROB/>")))
    except:
        pass
    t.check(
        "failed edit faults suspended machine",
        suspended_edit_machine.status == STATUS_FAULTED
        and suspended_edit_machine.fault.code == "static",
    )


def test_fsm(mut t: Tally) raises:
    print("fsm")
    var m = Machine(
        XMLform.parse(wf("<SET path='x'><NUM>1</NUM></SET>")),
        XMLform.parse("<data/>"),
    )
    var s: UInt64 = 0x9e3779b97f4a7c15
    var illegal = 0
    for _ in range(500):
        s = s * 6364136223846793005 + 1442695040888963407
        var to = Int(s % 6)
        if status_allows(m.status, to):
            m.move(to)
            if m.status != to:
                illegal += 1
            if m.status != STATUS_RUNNING:
                m.move(STATUS_RUNNING)
            continue
        var raised = False
        try:
            m.move(to)
        except:
            raised = True
        if not raised:
            illegal += 1
    t.check("randomized fuzz never reaches illegal state transition", illegal == 0)


def test_custom_operator(mut t: Tally) raises:
    print("custom operator")
    var registry = builtin_registry()
    _ = registry.register_stmt("LOG", "", "E", log_stmt)
    var machine = Machine(
        XMLform.parse(wf(
            "<LOG><ADD><NUM>1</NUM><NUM>2</NUM></ADD></LOG>"
        )),
        XMLform.parse("<data/>"),
        None,
        MachineLimits(),
        registry^,
    )
    machine.run()
    t.eq("test-registered LOG op", machine.output_text(), "log:3")


def frame_signature(m: Machine) raises -> String:
    var out = String("")
    for fr in m.stack:
        out += (
            String(fr.kind)
            + ":"
            + String(fr.doc)
            + ":"
            + String(fr.block_id)
            + ":"
            + String(fr.owner_id)
            + ":"
            + String(fr.cursor)
            + ";"
        )
    return out^


def test_frames(mut t: Tally) raises:
    print("frames")
    var m = machine(
        "<SEQ>"
        "<WHILE><GT><NUM>1</NUM><NUM>0</NUM></GT><BODY>"
        "<SEQ>"
        "<SET path='x'><NUM>1</NUM></SET>"
        "<PRINT><DIV><NUM>1</NUM><NUM>0</NUM></DIV></PRINT>"
        "</SEQ>"
        "</BODY></WHILE>"
        "</SEQ>"
    )
    var saw_nested = False
    var kept = False
    while m.status == STATUS_RUNNING:
        var before = frame_signature(m)
        _ = m.step()
        if m.is_failed():
            kept = frame_signature(m) == before
            break
        if len(m.stack) > 1:
            saw_nested = True
    t.check("faulting statement leaves frame stack unchanged", kept)
    t.check("fault observed with nested frames", saw_nested)


def test_invoke_static(mut t: Tally) raises:
    print("invoke static")
    var body = (
        "<INVOKE_STATIC name='Echo' into='result'>"
        "<TEXT>&lt;p&gt;hi&lt;/p&gt;</TEXT></INVOKE_STATIC>"
    )
    var table = invokable_table[Echo]()
    var m = invoke_machine(body, "<data/>", table)
    _ = m.step()
    t.check("INVOKE_STATIC reaches effect", m.status == STATUS_EFFECT)
    t.eq("invoke effect tag", x_tag(m.pending_effect.value().request), "invoke")
    t.eq(
        "invoke effect carries integer id",
        x_attr(m.pending_effect.value().request, "id", ""),
        "0",
    )
    t.eq("invoke effect carries $in", x_tag(x_child(m.pending_effect.value().request, 0)), "in")
    t.eq("payload expression evaluated exactly once", String(m.expr_steps), "1")
    var result = XMLform.parse("<result>ok</result>")
    m.resume(EffectResult.from_value(Value.from_text(result.toString())))
    m.run()
    t.eq("invoke result written to into", val(m.data, "result"), "<result>ok</result>")
    _ = result.setText("changed")
    t.eq("retained result is isolated", val(m.data, "result"), "<result>ok</result>")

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
        _ = invoke_machine(body, "<data/>", invokable_table[Writer](), CAP_PURE)
    except e:
        denied = "static" in String(e)
    t.check("undeclared capability fails static", denied)

    var runtime_denied = invoke_machine(
        "<INVOKE_STATIC name='Writer' into='result'>"
        "<TEXT>&lt;p&gt;hi&lt;/p&gt;</TEXT></INVOKE_STATIC>",
        "<data/>",
        invokable_table[Writer](),
        CAP_ALL,
    )
    runtime_denied.program_ref[].registry[].allowed_caps = CAP_PURE
    _ = runtime_denied.step()
    t.eq("capability mismatch faults denied", runtime_denied.fault.code, "denied")

    var bad = invoke_machine(
        "<INVOKE_STATIC name='Echo' into='result'><TEXT>not xml</TEXT></INVOKE_STATIC>",
        "<data/>",
        table,
    )
    _ = bad.step()
    t.eq("malformed payload is a type fault", bad.fault.code, "type")
    t.eq("malformed payload leaves data untouched", bad.data.toString(), "<data/>")

    var limited = invoke_machine(
        body,
        "<data/>",
        table,
        CAP_ALL,
        MachineLimits(max_output_bytes=1),
    )
    _ = limited.step()
    var too_big = False
    try:
        limited.resume(
            EffectResult.from_value(Value.from_text("<result>ok</result>"))
        )
    except e:
        too_big = "limit" in String(e)
    t.check(
        "oversized result raises limit with no write",
        too_big and val(limited.data, "result") == "<missing>"
        and limited.status == STATUS_EFFECT,
    )

    var edited = invoke_machine(body, "<data/>", table)
    _ = edited.step()
    var signature = frame_signature(edited)
    var snapshot = edited.data.toString()
    try:
        edited.edit(XMLform.parse(wf(
            "<INVOKE_STATIC name='Nope' into='result'><TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>"
        )))
    except:
        pass
    t.check(
        "edit with unregistered name is rejected atomically",
        edited.fault.code == "static" and edited.data.toString() == snapshot
        and frame_signature(edited) == signature,
    )

    var step_body = (
        "<SET path='x'><TEXT>1</TEXT></SET>"
        "<INVOKE_STATIC name='Echo' into='result'>"
        "<TEXT>&lt;p&gt;1&lt;/p&gt;</TEXT></INVOKE_STATIC>"
        "<PRINT><TEXT>done</TEXT></PRINT>"
    )
    var stepped = invoke_machine(step_body, "<data/>", table)
    while stepped.status == STATUS_RUNNING:
        _ = stepped.step()
    stepped.resume(EffectResult.from_value(Value.from_text("<r>x</r>")))
    stepped.run()
    var straight = invoke_machine(step_body, "<data/>", table)
    straight.run()
    straight.resume(EffectResult.from_value(Value.from_text("<r>x</r>")))
    straight.run()
    t.eq("step-by-step invoke output equals run", stepped.output_text(), straight.output_text())
    t.eq("step-by-step invoke data equals run", stepped.data.toString(), straight.data.toString())


def test_attribute_paths(mut t: Tally) raises:
    var read_attr = run(
        "<SET path='a'><GET path='x/@a'/></SET>"
        "<SET path='b'><EXISTS path='x/@b'/></SET>"
        "<RETURN><CONCAT><GET path='a'/><TEXT>|</TEXT><GET path='b'/></CONCAT></RETURN>",
        data_xml="<data><x a='42'/></data>",
    )
    t.eq("attribute path read", val(read_attr, "a"), "42")
    t.eq("attribute path exists", val(read_attr, "b"), "false")

    t.check(
        "attribute path write rejected",
        validate_fails(
            "<SET path='x/@a'><TEXT>1</TEXT></SET>",
            "read-only attribute path",
        ),
    )
    t.check(
        "attribute path copy source rejected",
        validate_fails(
            "<COPY from='x/@a' to='y'/>",
            "read-only attribute path",
        ),
    )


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
    t.check("char rejects noninteger", validate_fails("<SET path='c'><CHAR code='1.0'/></SET>", "not an integer"))

    var text = "<data> \n <x>  </x>\t</data>"
    var d = parse_data_xml(text)
    t.eq("data keeps whitespace", d.toString(), text)


def test_authoring_fixes(mut t: Tally) raises:
    var defaulted = run(
        "<SET path='n'><COUNT path='missing' default='7'/></SET>"
        + "<SET path='is_int'><EQ><COUNT path='missing' default='7'/><NUM>7</NUM></EQ></SET>",
        "<xrules/>",
        "<data><empty/></data>",
    )
    t.eq("count missing default", val(defaulted, "n"), "7")
    t.eq("count default is int", val(defaulted, "is_int"), "true")
    t.eq("count empty path", val(run("<SET path='n'><COUNT path='empty'/></SET>", "<xrules/>", "<data><empty/></data>"), "n"), "0")

    var renamed = run(
        "<COPY from='src/item' to='dst' as='renamed'/>",
        "<xrules/>",
        "<data><src><item><name>A</name></item></src></data>",
    )
    t.eq("copy as root tag", val(renamed, "dst/renamed/name"), "A")

    t.check(
        "count rejects noninteger default",
        validate_fails("<SET path='n'><COUNT path='missing' default='1.0'/></SET>", "not an integer"),
    )
    t.check(
        "substr rejects literal zero start",
        validate_fails("<SET path='s'><SUBSTR><TEXT>abc</TEXT><NUM>0</NUM><NUM>1</NUM></SUBSTR></SET>", "1-based"),
    )
    t.check(
        "copy rejects bad rename",
        validate_fails("<COPY from='src' to='dst' as='9bad'/>", "bad copy tag"),
    )


def test_u2_data_ops(mut t: Tally) raises:
    var items = "<data><items><item>1</item><item>2</item><item>3</item></items></data>"
    var counted = run("<SET path='n'><COUNT path='items'/></SET>", "<xrules/>", items)
    t.eq("count element children", val(counted, "n"), "3")

    var summed = run(
        "<SET path='total'><NUM>0</NUM></SET>"
        + "<FOREACH var='n' path='items'><BODY><SET path='total'>"
        + "<ADD><GET path='total'/><GET path='n'/></ADD>"
        + "</SET></BODY></FOREACH>",
        "<xrules/>",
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
        "<xrules/>",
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
        "<xrules/>",
        items,
    )
    t.eq("foreach loop control", val(looped, "out"), "1")

    var copied = run(
        "<COPY from='src/item' to='dst'/>"
        + "<SET path='src/item/name'><TEXT>B</TEXT></SET>",
        "<xrules/>",
        "<data><src><item><name>A</name></item></src></data>",
    )
    t.eq("copy deep clone", val(copied, "dst/item/name"), "A")

    var appended = run(
        "<APPEND path='list' tag='item'><TEXT>x</TEXT></APPEND>",
        "<xrules/>",
        "<data><list/></data>",
    )
    t.eq("append child", val(appended, "list/item"), "x")

    var removed = run(
        "<REMOVE path='items/item[2]'/>",
        "<xrules/>",
        items,
    )
    var remaining = get_path(removed, "items")
    if remaining:
        t.eq("remove child", String(len(remaining.value())), "2")
    else:
        t.check("remove child", False)

    t.check("count missing path faults", fails("<SET path='n'><COUNT path='missing'/></SET>", "path: undefined path"))
    t.check("count rejects bad path", validate_fails("<SET path='n'><COUNT path='bad[.x]'/></SET>", "invalid path"))
    t.check("foreach rejects bad var", validate_fails("<FOREACH var='9bad' path='items'><BODY></BODY></FOREACH>", "invalid var"))
    t.check("append rejects bad tag", validate_fails("<APPEND path='list' tag='9bad'><TEXT>x</TEXT></APPEND>", "bad append tag"))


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
                "<xrules/>",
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
        "split rejects empty separator",
        validate_fails("<SPLIT sep='' into='parts'><TEXT>a,b</TEXT></SPLIT>", "empty split separator"),
    )

    t.check(
        "split rejects empty expression separator",
        "empty split separator" in error_of(
            "<SPLIT into='parts'><SEP><TEXT></TEXT></SEP><TEXT>a,b</TEXT></SPLIT>"
        ),
    )
    t.check(
        "split rejects bad tag",
        validate_fails(
            "<SPLIT sep=',' tag='1bad' into='parts'><TEXT>a,b</TEXT></SPLIT>",
            "bad split tag",
        ),
    )
    t.check(
        "split rejects duplicate separator",
        validate_fails(
            "<SPLIT sep=',' into='parts'><SEP><TEXT>,</TEXT></SEP><TEXT>a,b</TEXT></SPLIT>",
            "duplicate split separator",
        ),
    )


def test_fault_control(mut t: Tally) raises:
    var caught_type = run(
        "<TRY><BODY><SET path='n'><TO_FLOAT><TEXT>abc</TEXT></TO_FLOAT></SET>"
        + "</BODY><CATCH code='type'><SET path='caught'>"
        + "<GET path='err/code'/></SET></CATCH></TRY>"
    )
    t.eq("catch type fault", val(caught_type, "caught"), "type")

    var caught_user = run(
        "<TRY><BODY><FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL></BODY>"
        + "<CATCH code='user'><SET path='msg'><GET path='err/message'/></SET>"
        + "</CATCH></TRY>"
    )
    t.check("FAIL message is catchable", "user: boom" in val(caught_user, "msg"))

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
    t.eq("uncaught fault code", uncaught.fault.code, "path")
    t.eq("finally after uncaught fault", val(uncaught.data, "log"), "finally")

    t.check(
        "FAIL rejects uncatchable code",
        validate_fails("<FAIL><TEXT>budget</TEXT><TEXT>no</TEXT></FAIL>", "uncatchable FAIL code"),
    )
    t.check(
        "CATCH rejects uncatchable code",
        validate_fails(
            "<TRY><BODY></BODY><CATCH code='static'></CATCH></TRY>",
            "uncatchable CATCH code",
        ),
    )
    t.check(
        "CATCH rejects depth",
        validate_fails(
            "<TRY><BODY></BODY><CATCH code='depth'></CATCH></TRY>",
            "uncatchable CATCH code",
        ),
    )
    t.check(
        "CATCH rejects rule",
        validate_fails(
            "<TRY><BODY></BODY><CATCH code='rule'></CATCH></TRY>",
            "uncatchable CATCH code",
        ),
    )


def test_effect_parts(mut t: Tally) raises:
    print("effect parts")
    var result = EffectResult()
    result.add_value("found_into", Value.from_text("true"))
    result.add_value("rev_into", Value.from_text("7"))
    result.add_tree("into", XMLform.parse("<order id='o1'/>"))
    t.check("parts present", result.has_parts())
    t.check("part count", len(result.parts) == 3)
    var found = result.part("found_into")
    var has_found = False
    if found:
        has_found = True
    t.check("found part exists", has_found)
    t.eq("found part kind", String(found.value().kind), String(EFFECT_PART_VALUE))
    t.eq("found part value", found.value().value.text, "true")
    var body = result.part("into")
    var has_body = False
    if body:
        has_body = True
    t.check("body part exists", has_body)
    t.eq("body part kind", String(body.value().kind), String(EFFECT_PART_TREE))
    t.eq("body part tag", x_tag(body.value().tree.value()), "order")
    var missing = result.part("nope")
    var no_missing = True
    if missing:
        no_missing = False
    t.check("missing part absent", no_missing)

    var parts_result = EffectResult()
    parts_result.add_tree("target", XMLform.parse("<order id='o1'/>"))
    parts_result.add_value("$out/flag", Value.from_text("1"))
    var pm = invoke_machine(
        "<INVOKE_STATIC name='Echo' into='target'><TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>",
        "<data><target stale='yes'><old/></target></data>",
        invokable_table[Echo](),
    )
    _ = pm.step()
    t.check("parts machine parks", pm.status == STATUS_EFFECT)
    pm.resume(parts_result)
    var pm_target = get_path(pm.data, "target")
    var has_pm_target = False
    if pm_target:
        has_pm_target = True
    t.check("parts writes tree target", has_pm_target)
    var pm_node = pm_target.value().copy()
    t.eq("parts tree tag", x_tag(pm_node), "target")
    t.eq("parts tree attr", pm_node.getAttribute("id", ""), "o1")
    t.check("parts clears stale attr", not pm_node.hasAttribute("stale"))
    var pm_flag = get_path(pm.result, "flag")
    var has_flag = False
    if pm_flag:
        has_flag = True
    t.check("parts writes out", has_flag)
    t.eq("parts out text", x_text(pm_flag.value()), "1")

    var bad = EffectResult()
    bad.add_tree("target", XMLform.parse("<changed/>"))
    bad.add_value("$in/x", Value.from_text("1"))
    var pm2 = invoke_machine(
        "<INVOKE_STATIC name='Echo' into='target'><TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>",
        "<data><target stale='yes'><old/></target></data>",
        invokable_table[Echo](),
    )
    _ = pm2.step()
    var pm2_before = pm2.data.toString()
    try:
        pm2.resume(bad)
        t.check("parts reject read-only", False)
    except e:
        t.check("parts reject read-only", fault_code(String(e)) == "static")
    t.eq("parts failure leaves data unchanged", pm2.data.toString(), pm2_before)
    t.check("parts failure leaves effect pending", pm2.status == STATUS_EFFECT)

    var f = Fault()
    t.eq("fault subcode default", f.subcode, "")
    var g = f.with_subcode("conflict")
    t.eq("fault subcode set", g.subcode, "conflict")
    t.eq("fault subcode leaves code", g.code, "")


def test_effect_result_graft(mut t: Tally) raises:
    print("effect result")
    var table = invokable_table[Echo]()
    var body = (
        "<INVOKE_STATIC name='Echo' into='target'>"
        "<TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>"
    )
    var m = invoke_machine(
        body, "<data><target stale='yes'><old/></target></data>", table
    )
    _ = m.step()
    t.check("graft machine parks", m.status == STATUS_EFFECT)
    var result = XMLform.parse("<new a='1'><child>text</child></new>")
    m.resume(EffectResult.from_tree(result))
    m.run()
    var found = get_path(m.data, "target")
    var has_target = False
    if found:
        has_target = True
    t.check("graft target exists", has_target)
    var target = found.value().copy()
    t.eq("graft keeps target tag", x_tag(target), "target")
    t.check("graft clears target attrs", not target.hasAttribute("stale"))
    t.eq("graft copies result attrs", target.getAttribute("a", ""), "1")
    var child = x_child(target, 0)
    t.eq("graft copies result children", x_tag(child), "child")
    t.eq("graft copies child text", x_text(child), "text")
    _ = result.setAttribute("a", "changed")
    t.eq(
        "graft result is isolated",
        target.getAttribute("a", ""),
        "1",
    )

    var limits = MachineLimits()
    limits.max_output_bytes = 8
    var guarded = invoke_machine(
        body,
        "<data><target stale='yes'><old/></target></data>",
        table,
        CAP_ALL,
        limits,
    )
    _ = guarded.step()
    var before = guarded.data.toString()
    try:
        guarded.resume(EffectResult.from_tree(result))
        t.check("graft limit faults", False)
    except e:
        t.check("graft limit faults", fault_code(String(e)) == "limit")
    t.eq("graft limit leaves data unchanged", guarded.data.toString(), before)
    t.check("graft limit leaves effect pending", guarded.status == STATUS_EFFECT)

    var final_limits = MachineLimits(max_output_bytes=12)
    var final_guarded = invoke_machine(
        body,
        "<data><target stale='yes'><old/></target></data>",
        table,
        CAP_ALL,
        final_limits,
    )
    _ = final_guarded.step()
    var final_before = final_guarded.data.toString()
    try:
        final_guarded.resume(EffectResult.from_tree(XMLform.parse("<p a='1'/>")))
        t.check("final committed tree limit faults", False)
    except e:
        t.check("final committed tree limit faults", fault_code(String(e)) == "limit")
    t.eq("final tree limit leaves data unchanged", final_guarded.data.toString(), final_before)
    t.check("final tree limit leaves effect pending", final_guarded.status == STATUS_EFFECT)

    var scalar_guarded = invoke_machine(
        body,
        "<data><target long='aaaaaaaaaaaaaaaaaaaa'><old/></target></data>",
        table,
        CAP_ALL,
        MachineLimits(max_output_bytes=4),
    )
    _ = scalar_guarded.step()
    var scalar_before = scalar_guarded.data.toString()
    try:
        scalar_guarded.resume(EffectResult.from_value(Value.from_text("ok")))
        t.check("final committed scalar limit faults", False)
    except e:
        t.check("final committed scalar limit faults", fault_code(String(e)) == "limit")
    t.eq("final scalar limit leaves data unchanged", scalar_guarded.data.toString(), scalar_before)
    t.check("final scalar limit leaves effect pending", scalar_guarded.status == STATUS_EFFECT)


def test_native_sandbox(mut t: Tally) raises:
    var table = invokable_table[FsWrite, FsRead, FsExists]()
    var ctx = NativeCtx("tests/golden")

    var write_payload = XMLform("payload")
    var write_path = write_payload.addElement("path")
    _ = write_path.setText("sandbox_probe.txt")
    var write_text = write_payload.addElement("text")
    _ = write_text.setText("hello")
    var written = invoke_native(table, 0, write_payload, ctx.copy())
    t.eq("Fs.write confined", written.canonical(), "<result>ok</result>")

    var read_payload = XMLform("payload")
    var read_path = read_payload.addElement("path")
    _ = read_path.setText("sandbox_probe.txt")
    var read = invoke_native(table, 1, read_payload, ctx.copy())
    t.eq("Fs.read confined", read.canonical(), "<result>hello</result>")

    var exists_payload = XMLform("payload")
    var exists_path = exists_payload.addElement("path")
    _ = exists_path.setText("sandbox_probe.txt")
    var exists = invoke_native(table, 2, exists_payload, ctx.copy())
    t.eq("Fs.exists confined", exists.canonical(), "<result>true</result>")

    var escape_payload = XMLform("payload")
    var escape_path = escape_payload.addElement("path")
    _ = escape_path.setText("../mxrun.mojo")
    try:
        _ = invoke_native(table, 1, escape_payload, ctx.copy())
        t.check("Fs.read rejects escape", False)
    except e:
        t.check("Fs.read rejects escape", fault_code(String(e)) == "denied")

    var absolute_payload = XMLform("payload")
    var absolute_path = absolute_payload.addElement("path")
    _ = absolute_path.setText("/etc/passwd")
    try:
        _ = invoke_native(table, 1, absolute_payload, ctx.copy())
        t.check("Fs.read rejects absolute path", False)
    except e:
        t.check(
            "Fs.read rejects absolute path", fault_code(String(e)) == "denied"
        )

    var tiny_ctx = NativeCtx("tests/golden", 2)
    try:
        _ = invoke_native(table, 1, read_payload, tiny_ctx)
        t.check("Fs.read enforces byte limit", False)
    except e:
        t.check("Fs.read enforces byte limit", fault_code(String(e)) == "limit")


def request_input(m: Machine) raises -> XMLform:
    var input = XMLform("in")
    var request = m.pending_effect.value().request
    for child in request.children():
        if x_tag(child) == "in":
            input = XMLform.parse(child.text().copy(), data_limits())
    return input^


def test_json_native(mut t: Tally) raises:
    print("json native")
    var tree = parse_json("{\"a\":[1,true,null,\"x\"],\"s\":\"hi\\n\",\"u\":\"é\"}")
    t.eq(
        "JSON round-trip is byte-stable",
        stringify_json(tree),
        "{\"a\":[1,true,null,\"x\"],\"s\":\"hi\\n\",\"u\":\"é\"}",
    )
    var spaces = parse_json("{\"s\":\" \"}")
    t.eq("JSON preserves string whitespace", stringify_json(spaces), "{\"s\":\" \"}")

    var duplicate = False
    try:
        _ = parse_json("{\"a\":1,\"a\":2}")
    except e:
        duplicate = fault_code(String(e)) == "native"
    t.check("JSON duplicate key faults native", duplicate)

    var surrogate = False
    try:
        _ = parse_json("\"\\ud800\"")
    except e:
        surrogate = fault_code(String(e)) == "native"
    t.check("JSON lone surrogate faults native", surrogate)

    var bad_number = XMLform("json")
    _ = bad_number.setAttribute("jt", "number")
    _ = bad_number.setText("01")
    var invalid_number = False
    try:
        _ = stringify_json(bad_number)
    except e:
        invalid_number = fault_code(String(e)) == "native"
    t.check("JSON stringifier rejects invalid number", invalid_number)

    var table = invokable_table[JsonParse, JsonStringify]()
    var parsed = invoke_machine(
        "<INVOKE_STATIC name='Json.parse' into='parsed'>"
        "<TEXT>&lt;payload&gt;&lt;text&gt;{\"a\":1}&lt;/text&gt;&lt;/payload&gt;</TEXT>"
        "</INVOKE_STATIC>",
        "<data/>",
        table,
    )
    _ = parsed.step()
    var parse_result = invoke_native(table, 0, request_input(parsed), NativeCtx("."))
    parsed.resume(parse_result)
    parsed.run()
    t.eq(
        "Json.parse grafts typed tree",
        parsed.data.toString(),
        "<data><parsed jt=\"object\"><_ jk=\"a\" jt=\"number\">1</_></parsed></data>",
    )

    var source = (
        "<data><payload><json jt=\"object\">"
        "<_ jk=\"a\" jt=\"number\">1</_>"
        "</json></payload></data>"
    )
    var stringify = invoke_machine(
        "<INVOKE_STATIC name='Json.stringify' into='json' from='payload/json'/>",
        source,
        table,
    )
    _ = stringify.step()
    var stringify_result = invoke_native(table, 1, request_input(stringify), NativeCtx("."))
    stringify.resume(stringify_result)
    stringify.run()
    t.eq("Json.stringify from path", val(stringify.data, "json"), "{\"a\":1}")

    var combined = False
    try:
        _ = invoke_machine(
            "<INVOKE_STATIC name='Json.stringify' into='json' from='payload/json'>"
            "<TEXT>&lt;payload/&gt;</TEXT></INVOKE_STATIC>",
            source,
            table,
        )
    except e:
        combined = "static" in String(e)
    t.check("INVOKE_STATIC rejects from with expression", combined)


def main() raises:
    var t = Tally()
    test_values(t)
    test_floats(t)
    test_float_property(t)
    test_comparison(t)
    test_paths(t)
    test_attribute_paths(t)
    test_char_and_data_text(t)
    test_authoring_fixes(t)
    test_native_sandbox(t)
    test_u2_data_ops(t)
    test_string_ops(t)
    test_fault_control(t)
    test_control(t)
    test_rules(t)
    test_validation(t)
    test_machine(t)
    test_fault_codes(t)
    test_fsm(t)
    test_frames(t)
    test_invoke_static(t)
    test_effect_parts(t)
    test_effect_result_graft(t)
    test_json_native(t)
    test_custom_operator(t)
    print("")
    print(String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("tests failed")
