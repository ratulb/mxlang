from mxtree import XMLform

from mxlang import (
    STATUS_EFFECT,
    Machine,
    MachineLimits,
    get_path,
    x_attr,
    x_tag,
    x_text,
)
from mxlang.registry import copy_effect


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


def run(
    body: String,
    rules_xml: String = "<xrules/>",
    data_xml: String = "<data/>",
    fuel: Int = 100000,
) raises -> Machine:
    var m = Machine(
        XMLform.parse(wf(body)),
        XMLform.parse(data_xml),
        XMLform.parse(rules_xml),
        MachineLimits(fuel=fuel),
    )
    m.run(fuel)
    return m^


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def rejects_unknown_tag() -> Bool:
    try:
        var m = Machine(
            XMLform.parse("<workflow><NOPE/></workflow>"),
            XMLform.parse("<data/>"),
            XMLform.parse("<xrules/>"),
        )
        m.run()
    except e:
        return True
    return False


def test_eq(mut t: Tally) raises:
    var m = run(
        "<SET path='eq'><EQ><NUM>1</NUM><NUM>1</NUM></EQ></SET>"
        + "<SET path='ne'><EQ><TEXT>a</TEXT><TEXT>b</TEXT></EQ></SET>"
    )
    t.check("EQ true", val(m.data, "eq") == "true")
    t.check("EQ false", val(m.data, "ne") == "false")


def test_if(mut t: Tally) raises:
    var m = run(
        "<IF><EQ><NUM>1</NUM><NUM>1</NUM></EQ>"
        + "<THEN><SET path='x'><TEXT>then</TEXT></SET></THEN>"
        + "<ELSE><SET path='x'><TEXT>else</TEXT></SET></ELSE></IF>"
    )
    t.eq("IF THEN", val(m.data, "x"), "then")

    var m2 = run(
        "<IF><EQ><NUM>1</NUM><NUM>2</NUM></EQ>"
        + "<THEN><SET path='x'><TEXT>then</TEXT></SET></THEN>"
        + "<ELSE><SET path='x'><TEXT>else</TEXT></SET></ELSE></IF>"
    )
    t.eq("IF ELSE", val(m2.data, "x"), "else")


def test_return(mut t: Tally) raises:
    var m = run("<RETURN><TEXT>ok</TEXT></RETURN><SET path='x'><TEXT>no</TEXT></SET>")
    t.check("RETURN done", m.is_done())
    t.eq("RETURN value", x_text(m.result), "ok")
    t.check("RETURN stops", val(m.data, "x") == "<missing>")


def test_break_continue(mut t: Tally) raises:
    var m = run(
        "<SET path='n'><NUM>0</NUM></SET>"
        + "<WHILE><LT><GET path='n'/><NUM>5</NUM></LT><BODY>"
        + "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET>"
        + "<IF><EQ><GET path='n'/><NUM>2</NUM></EQ><THEN><CONTINUE/></THEN></IF>"
        + "<IF><EQ><GET path='n'/><NUM>4</NUM></EQ><THEN><BREAK/></THEN></IF>"
        + "</BODY></WHILE>"
    )
    t.eq("CONTINUE", val(m.data, "n"), "4")
    t.check("BREAK", m.is_done())


def test_finally_catch(mut t: Tally) raises:
    var m = run(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><SET path='log'><CONCAT><GET path='log'/><TEXT>body</TEXT></CONCAT></SET></BODY>"
        + "<FINALLY><SET path='log'><CONCAT><GET path='log'/><TEXT>finally</TEXT></CONCAT></SET></FINALLY></TRY>"
    )
    t.eq("FINALLY after body", val(m.data, "log"), "bodyfinally")

    var m2 = run(
        "<SET path='log'><TEXT></TEXT></SET>"
        + "<TRY><BODY><FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL></BODY>"
        + "<CATCH code='user'><SET path='log'><CONCAT><GET path='log'/><TEXT>catch</TEXT></CONCAT></SET></CATCH>"
        + "<FINALLY><SET path='log'><CONCAT><GET path='log'/><TEXT>finally</TEXT></CONCAT></SET></FINALLY></TRY>"
    )
    t.eq("CATCH + FINALLY", val(m2.data, "log"), "catchfinally")
    t.check("CATCH catches", m2.is_done())
    t.eq("uncaught fault code", run("<FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL>").fault.code, "user")
    t.check("faulted", run("<FAIL><TEXT>user</TEXT><TEXT>boom</TEXT></FAIL>").is_failed())


def test_call(mut t: Tally) raises:
    var rules = (
        "<xrules>"
        + "<xrule name='id' params='x'><RETURN><GET path='x'/></RETURN></xrule>"
        + "</xrules>"
    )
    var m = run(
        "<CALL rule='id' into='y'><ARG name='x'><TEXT>ok</TEXT></ARG></CALL>",
        rules_xml=rules,
    )
    t.eq("CALL", val(m.data, "y"), "ok")


def test_effect(mut t: Tally) raises:
    var m = run("<SEND to='a' type='ping'><TEXT>hello</TEXT></SEND>")
    t.check("STATUS_EFFECT", m.status == STATUS_EFFECT)
    if m.pending_effect:
        t.check("effect parks", True)
        var e = copy_effect(m.pending_effect.value())
        t.check("effect request", x_tag(e.request) == "message")
        t.eq("effect target", x_attr(e.request, "to", ""), "a")
        t.eq("effect type", x_attr(e.request, "type", ""), "ping")
        t.eq("effect seq", String(e.effect_seq), "0")
    else:
        t.check("effect present", False)


def test_fuel(mut t: Tally) raises:
    var m = run("<SET path='a'><NUM>1</NUM></SET><SET path='b'><NUM>2</NUM></SET>", fuel=1)
    t.check("fuel suspends", m.is_suspended())
    t.eq("budget fault", m.fault.code, "budget")


def test_unknown(mut t: Tally):
    t.check("unknown tag rejects", rejects_unknown_tag())


def main() raises:
    print("mxlang conformance (current seed baseline)")
    var t = Tally()
    test_eq(t)
    test_if(t)
    test_return(t)
    test_break_continue(t)
    test_finally_catch(t)
    test_call(t)
    test_effect(t)
    test_fuel(t)
    test_unknown(t)
    print("  total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed != 0:
        raise Error("mxlang conformance failed")
