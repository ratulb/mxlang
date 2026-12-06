# `mxlang::XRule`: inline xrule declarations, symbols, params, and calls.
from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_FAULTED,
    Machine,
    Program,
    embedding_registry,
    get_path,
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

    def eq(mut self, name: String, got: String, want: String):
        if got == want:
            self.passed += 1
            print("  ok    " + name)
        else:
            self.failed += 1
            print("  FAIL  " + name + "  got='" + got + "' want='" + want + "'")


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def machine(var sources: List[XMLform], data_xml: String = "<data/>") raises -> Machine:
    var program = Program(sources^, embedding_registry())
    return Machine(program^, XMLform.parse(data_xml))


def main() raises:
    print("mxlang XRule inline declarations + params")
    var t = Tally()

    var s1 = List[XMLform]()
    s1.append(
        XMLform.parse(
            "<workflow name='main' entry='start'>"
            "<task name='start'><CALL rule='double' into='r'>"
            "<ARG name='n'><NUM>3</NUM></ARG></CALL></task>"
            "<xrule name='double' params='n'>"
            "<RETURN><MUL><GET path='n'/><NUM>2</NUM></MUL></RETURN>"
            "</xrule></workflow>"
        )
    )
    var m1 = machine(s1^)
    m1.run()
    t.check("inline xrule DONE", m1.status == STATUS_DONE)
    t.eq("inline xrule result", val(m1.data(), "r"), "6")

    var s2 = List[XMLform]()
    s2.append(
        XMLform.parse(
            "<workflow name='main' entry='start'>"
            "<task name='start'><CALL rule='needs'/></task>"
            "<xrule name='needs' params='a'><RETURN><GET path='a'/></RETURN>"
            "</xrule></workflow>"
        )
    )
    var m2 = machine(s2^)
    m2.run()
    t.check("missing ARG faults", m2.status == STATUS_FAULTED)
    t.check("missing ARG code", m2.fault_code() == "static")

    var s3 = List[XMLform]()
    s3.append(
        XMLform.parse(
            "<workflow entry='start'><task name='start'>"
            "<CALL rule='jump'/><SET path='skipped'><TEXT>no</TEXT></SET>"
            "</task><task name='done'><SET path='route'><TEXT>done</TEXT>"
            "</SET></task>"
            "<xrule name='jump'><next to='done'/></xrule></workflow>"
        )
    )
    var m3 = machine(s3^)
    m3.run()
    t.check("xrule next DONE", m3.status == STATUS_DONE)
    t.eq("xrule next jumps workflow", val(m3.data(), "route"), "done")
    t.eq("xrule next skips rest", val(m3.data(), "skipped"), "<missing>")

    var s4 = List[XMLform]()
    s4.append(XMLform.parse("<SEQ name='main'/>"))
    s4.append(
        XMLform.parse(
            "<SEQ name='lib'><xrule name='dup'/><xrule name='dup'/></SEQ>"
        )
    )
    var dup_rejected = False
    try:
        _ = Program(s4^, embedding_registry())
    except e:
        dup_rejected = String(e).find("duplicate") >= 0
    t.check("duplicate xrule rejected", dup_rejected)

    var s5 = List[XMLform]()
    s5.append(
        XMLform.parse(
            "<workflow name='main' entry='start'><task name='start'>"
            "<xrule name='mark'><SET path='inline'><TEXT>ran</TEXT></SET>"
            "</xrule></task></workflow>"
        )
    )
    var m5 = machine(s5^)
    m5.run()
    t.check("inline declaration DONE", m5.status == STATUS_DONE)
    t.eq("inline declaration is no-op", val(m5.data(), "inline"), "<missing>")

    var s6 = List[XMLform]()
    s6.append(
        XMLform.parse(
            "<workflow name='main' entry='start'><task name='start'>"
            "<CALL rule='mark' into='called'/></task>"
            "<xrule name='mark'><SET path='local'><TEXT>yes</TEXT></SET>"
            "<RETURN><TEXT>done</TEXT></RETURN></xrule></workflow>"
        )
    )
    var m6 = machine(s6^)
    m6.run()
    t.check("called xrule DONE", m6.status == STATUS_DONE)
    t.eq("called xrule returns", val(m6.data(), "called"), "done")
    t.eq("xrule scratch is isolated", val(m6.data(), "local"), "<missing>")

    var s7 = List[XMLform]()
    s7.append(
        XMLform.parse(
            "<SEQ name='main'><CALL rule='lib' into='r'/></SEQ>"
        )
    )
    s7.append(
        XMLform.parse(
            "<SEQ name='library'><xrule name='lib'><RETURN><TEXT>from-lib"
            "</TEXT></RETURN></xrule></SEQ>"
        )
    )
    var m7 = machine(s7^)
    m7.run()
    t.check("cross-unit xrule DONE", m7.status == STATUS_DONE)
    t.eq("cross-unit xrule result", val(m7.data(), "r"), "from-lib")

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_xrule failed")
