from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_FAULTED,
    STATUS_SUSPENDED,
    Machine,
    MachineLimits,
    Program,
    embedding_registry,
    get_path,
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


def run(
    body: String,
    rules_xml: String = "",
    data_xml: String = "<data/>",
    fuel: Int = 100000,
) raises -> Machine:
    var sources = List[XMLform]()
    sources.append(XMLform.parse("<SEQ>" + body + "</SEQ>"))
    if rules_xml.byte_length() > 0:
        sources.append(XMLform.parse(rules_xml))
    var program = Program(sources^, embedding_registry())
    var m = Machine(program^, XMLform.parse(data_xml), limits=MachineLimits(fuel=fuel))
    m.run()
    return m^


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def test_eq(mut t: Tally) raises:
    var m = run(
        "<SET path='eq'><EQ><NUM>1</NUM><NUM>1</NUM></EQ></SET>"
        + "<SET path='ne'><EQ><TEXT>a</TEXT><TEXT>b</TEXT></EQ></SET>"
    )
    t.check("EQ true", val(m.data(), "eq") == "true")
    t.check("EQ false", val(m.data(), "ne") == "false")


def test_if(mut t: Tally) raises:
    var m = run(
        "<IF><EQ><NUM>1</NUM><NUM>1</NUM></EQ>"
        + "<THEN><SET path='x'><TEXT>then</TEXT></SET></THEN>"
        + "<ELSE><SET path='x'><TEXT>else</TEXT></SET></ELSE></IF>"
    )
    t.eq("IF THEN", val(m.data(), "x"), "then")

    var m2 = run(
        "<IF><EQ><NUM>1</NUM><NUM>2</NUM></EQ>"
        + "<THEN><SET path='x'><TEXT>then</TEXT></SET></THEN>"
        + "<ELSE><SET path='x'><TEXT>else</TEXT></SET></ELSE></IF>"
    )
    t.eq("IF ELSE", val(m2.data(), "x"), "else")


def test_return(mut t: Tally) raises:
    var m = run("<RETURN><TEXT>ok</TEXT></RETURN><SET path='x'><TEXT>no</TEXT></SET>")
    t.check("RETURN done", m.status == STATUS_DONE)
    t.eq("RETURN value", m.result().canonical(), "ok")
    t.check("RETURN stops", val(m.data(), "x") == "<missing>")


def test_break_continue(mut t: Tally) raises:
    var m = run(
        "<SET path='n'><NUM>0</NUM></SET>"
        + "<WHILE><LT><GET path='n'/><NUM>5</NUM></LT><BODY>"
        + "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET>"
        + "<IF><EQ><GET path='n'/><NUM>2</NUM></EQ><THEN><CONTINUE/></THEN></IF>"
        + "<IF><EQ><GET path='n'/><NUM>4</NUM></EQ><THEN><BREAK/></THEN></IF>"
        + "</BODY></WHILE>"
    )
    t.eq("CONTINUE", val(m.data(), "n"), "4")
    t.check("BREAK", m.status == STATUS_DONE)


def test_finally_catch(mut t: Tally) raises:
    var m = run(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><SET path='log'><CONCAT><GET path='log'/><TEXT>body</TEXT></CONCAT></SET></BODY>"
        + "<FINALLY><SET path='log'><CONCAT><GET path='log'/><TEXT>finally</TEXT></CONCAT></SET></FINALLY></TRY>"
    )
    t.eq("FINALLY after body", val(m.data(), "log"), "bodyfinally")

    var m2 = run(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL></BODY>"
        + "<CATCH code='user'><SET path='log'><CONCAT><GET path='log'/><TEXT>catch</TEXT></CONCAT></SET></CATCH>"
        + "<FINALLY><SET path='log'><CONCAT><GET path='log'/><TEXT>finally</TEXT></CONCAT></SET></FINALLY></TRY>"
    )
    t.eq("CATCH + FINALLY", val(m2.data(), "log"), "catchfinally")
    t.check("CATCH catches", m2.status == STATUS_DONE)
    var uncaught = run("<FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL>")
    t.eq("uncaught fault code", uncaught.fault_code(), "user")
    t.check("faulted", uncaught.status == STATUS_FAULTED)


def test_call(mut t: Tally) raises:
    var rules = (
        "<xrule name='id' params='x'><RETURN><GET path='x'/></RETURN></xrule>"
    )
    var m = run(
        "<CALL rule='id' into='y'><ARG name='x'><TEXT>ok</TEXT></ARG></CALL>",
        rules_xml=rules,
    )
    t.eq("CALL", val(m.data(), "y"), "ok")


def test_fuel(mut t: Tally) raises:
    var m = run("<SET path='a'><NUM>1</NUM></SET><SET path='b'><NUM>2</NUM></SET>", fuel=1)
    t.check("fuel suspends", m.status == STATUS_SUSPENDED)
    t.eq("budget fault", m.fault_code(), "budget")


def test_unknown(mut t: Tally) raises:
    var m = run("<NOPE/>")
    t.check("unknown tag faults", m.status == STATUS_FAULTED)


def main() raises:
    print("mxlang conformance (target kernel)")
    var t = Tally()
    test_eq(t)
    test_if(t)
    test_return(t)
    test_break_continue(t)
    test_finally_catch(t)
    test_call(t)
    test_fuel(t)
    test_unknown(t)
    print("  total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed != 0:
        raise Error("mxlang conformance failed")
