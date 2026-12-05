from std.collections import List

from mxtree import XMLform
from mxlang import DIRECTIVE_STAY, Machine, Value, validate, get_path, x_text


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
    return "<workflow name='g' version='1'>" + body + "</workflow>"


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def machine(
    body: String,
    data_xml: String = "<data/>",
    rules_xml: String = "<xrules/>",
) raises -> Machine:
    return Machine(
        XMLform.parse(wf(body)),
        XMLform.parse(data_xml),
        XMLform.parse(rules_xml),
    )


def run(
    body: String,
    data_xml: String = "<data/>",
    rules_xml: String = "<xrules/>",
) raises -> XMLform:
    var data = XMLform.parse(data_xml)
    var m = Machine(
        XMLform.parse(wf(body)),
        data,
        XMLform.parse(rules_xml),
    )
    m.run()
    return data^


def validate_fails(program: String, needle: String) raises -> Bool:
    try:
        validate(XMLform.parse(program))
    except e:
        return needle in String(e)
    return False


def run_fails(body: String, needle: String) raises -> Bool:
    try:
        var m = machine(body)
        m.run()
        if m.fault.code.byte_length() > 0:
            return needle in m.fault.message
    except e:
        return needle in String(e)
    return False


def test_basic(mut t: Tally) raises:
    print("graph traversal")
    var d = run(
        "<start name='start'>"
        "<SET path='status'><TEXT>new</TEXT></SET>"
        "<next node='middle'/>"
        "</start>"
        "<node name='middle'><SET path='status'><TEXT>done</TEXT></SET></node>"
    )
    t.eq("start runs body then jumps", val(d, "status"), "done")
    d = run(
        "<start name='start'><SET path='a'><NUM>1</NUM></SET><next node='stop'/></start>"
        "<end name='stop'/>"
        "<node name='never'><SET path='b'><NUM>2</NUM></SET></node>"
    )
    t.eq("end node stops traversal", val(d, "a"), "1")
    t.eq("workflow after end does not run", val(d, "b"), "<missing>")
    d = run(
        "<start name='start'><SET path='a'><NUM>1</NUM></SET></start>"
        "<node name='never'><SET path='b'><NUM>2</NUM></SET></node>"
    )
    t.eq("body without next ends workflow", val(d, "a"), "1")
    t.eq("unreached node stays untouched", val(d, "b"), "<missing>")


def test_guards(mut t: Tally) raises:
    print("guarded edges")
    var body = (
        "<start name='start'>"
        "<IF><GT><GET path='n'/><NUM>10</NUM></GT>"
        "<THEN><next node='high'/></THEN>"
        "<ELSE><next node='low'/></ELSE></IF>"
        "</start>"
        "<node name='high'><SET path='route'><TEXT>high</TEXT></SET></node>"
        "<node name='low'><SET path='route'><TEXT>low</TEXT></SET></node>"
    )
    t.eq("then edge", val(run(body, "<data><n>20</n></data>"), "route"), "high")
    t.eq("else edge", val(run(body, "<data><n>2</n></data>"), "route"), "low")
    var d = run(
        "<start name='start'><next node='first'/><next node='second'/></start>"
        "<node name='first'><SET path='route'><TEXT>first</TEXT></SET></node>"
        "<node name='second'><SET path='route'><TEXT>second</TEXT></SET></node>"
    )
    t.eq("last executed edge wins", val(d, "route"), "second")
    d = run(
        "<start name='start'>"
        "<FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>3</NUM></TO><BODY>"
        "<IF><EQ><GET path='i'/><NUM>2</NUM></EQ>"
        "<THEN><next node='two'/></THEN></IF>"
        "</BODY></FOR>"
        "<SET path='after_loop'><TEXT>yes</TEXT></SET>"
        "</start>"
        "<node name='two'><SET path='route'><TEXT>two</TEXT></SET></node>"
    )
    t.eq("edge inside loop is deferred", val(d, "after_loop"), "yes")
    t.eq("deferred edge still jumps", val(d, "route"), "two")


def test_decisions(mut t: Tally) raises:
    print("decisions")
    var d = run(
        "<start name='start'><next node='route'/></start>"
        "<decision name='route'>"
        "<IF><EXISTS path='ok'/><THEN><next node='yes'/></THEN>"
        "<ELSE><next node='no'/></ELSE></IF>"
        "</decision>"
        "<node name='yes'><SET path='answer'><TEXT>yes</TEXT></SET></node>"
        "<node name='no'><SET path='answer'><TEXT>no</TEXT></SET></node>"
    , "<data><ok/></data>")
    t.eq("decision picks a node", val(d, "answer"), "yes")
    t.check("decision with no edge faults", run_fails(
        "<start name='start'><next node='route'/></start>"
        "<decision name='route'><SET path='x'><NUM>1</NUM></SET></decision>",
        "rule",
    ))


def test_validation(mut t: Tally) raises:
    print("validation")
    t.check("unknown edge target", validate_fails(wf(
        "<start name='start'><next node='missing'/></start>"
    ), "unknown node target"))
    t.check("duplicate node names", validate_fails(wf(
        "<start name='start'/><node name='start'/>"
    ), "duplicate node name"))
    t.check("missing node name", validate_fails(wf("<node/>"), "needs a name"))
    t.check("unknown entry", validate_fails(
        "<workflow entry='nope'><start name='start'/></workflow>",
        "entry node",
    ))
    t.check("next outside graph", validate_fails(
        wf("<SET path='x'><NUM>1</NUM></SET><next node='x'/>"),
        "outside a graph node",
    ))
    t.check("mixed graph and block", validate_fails(wf(
        "<start name='start'/><SET path='x'><NUM>1</NUM></SET>"
    ), "graph node or statement expected"))
    t.check("end node must be empty", validate_fails(wf(
        "<start name='start'/><end name='stop'><SET path='x'><NUM>1</NUM></SET></end>"
    ), "at most 0"))
    var entry_program = XMLform.parse(
        "<workflow entry='second'>"
        "<node name='first'><SET path='which'><TEXT>first</TEXT></SET></node>"
        "<node name='second'><SET path='which'><TEXT>second</TEXT></SET></node>"
        "</workflow>"
    )
    var entry_data = XMLform.parse("<data/>")
    var em = Machine(entry_program, entry_data)
    em.run()
    t.eq("entry selects a non-start node", val(entry_data, "which"), "second")


def test_machine(mut t: Tally) raises:
    print("machine")
    var src = wf(
        "<start name='start'>"
        "<SET path='n'><NUM>0</NUM></SET>"
        "<WHILE><LT><GET path='n'/><NUM>3</NUM></LT><BODY>"
        "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET>"
        "</BODY></WHILE>"
        "<next node='done'/>"
        "</start>"
        "<end name='done'/>"
    )
    var d1 = XMLform.parse("<data/>")
    var m1 = Machine(XMLform.parse(src), d1)
    var guard = 0
    while m1.step().code == DIRECTIVE_STAY:
        guard += 1
        if guard > 1000:
            break
    var d2 = XMLform.parse("<data/>")
    var m2 = Machine(XMLform.parse(src), d2)
    m2.run()
    t.eq("step-by-step graph result", val(d1, "n"), "3")
    t.eq("run agrees", val(d2, "n"), "3")
    t.check("step count agrees", m1.steps == m2.steps)
    t.check("graph is done", m1.is_done())

    var old = wf(
        "<start name='start'>"
        "<SET path='first'><TEXT>old</TEXT></SET>"
        "<next node='a'/>"
        "</start>"
        "<node name='a'><SET path='route'><TEXT>a</TEXT></SET></node>"
        "<node name='b'><SET path='route'><TEXT>b</TEXT></SET></node>"
    )
    var edit_data = XMLform.parse("<data/>")
    var em = Machine(XMLform.parse(old), edit_data)
    _ = em.step()
    em.edit(XMLform.parse(wf(
        "<start name='start'>"
        "<SET path='first'><TEXT>new</TEXT></SET>"
        "<next node='b'/>"
        "</start>"
        "<node name='a'><SET path='route'><TEXT>a</TEXT></SET></node>"
        "<node name='b'><SET path='route'><TEXT>edited</TEXT></SET></node>"
    )))
    em.run()
    t.eq("edited edge takes effect", val(edit_data, "route"), "edited")
    t.eq("executed statement stays committed", val(edit_data, "first"), "old")

    var pending_data = XMLform.parse("<data/>")
    var pm = Machine(XMLform.parse(old), pending_data)
    _ = pm.step()
    _ = pm.step()
    var rejected = False
    try:
        pm.edit(XMLform.parse(wf(
            "<start name='start'>"
            "<SET path='route'><TEXT>old</TEXT></SET>"
            "<next node='a'/>"
            "</start>"
            "<node name='b'><SET path='route'><TEXT>b</TEXT></SET></node>"
        )))
    except:
        rejected = True
    t.check("edit cannot remove a pending target", rejected)

    var rules = XMLform.parse(
        "<xrules><xrule name='mark' params=''><RETURN><TEXT>called</TEXT></RETURN></xrule></xrules>"
    )
    var call_data = XMLform.parse("<data/>")
    var cm = Machine(
        XMLform.parse(wf(
            "<start name='start'><CALL rule='mark' into='result'/></start>"
        )),
        call_data,
        rules,
    )
    cm.run()
    t.eq("CALL works inside a node", val(call_data, "result"), "called")


def main() raises:
    var t = Tally()
    test_basic(t)
    test_guards(t)
    test_decisions(t)
    test_validation(t)
    test_machine(t)
    print("")
    print(String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("tests failed")
