# `mxlang::XRule`: xrules library units, symbols, params, and workflow calls.
from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_FAULTED,
    ActivationMachine,
    TargetProgram,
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


def machine(var sources: List[XMLform], data_xml: String = "<data/>") raises -> ActivationMachine:
    var program = TargetProgram(sources^, embedding_registry())
    return ActivationMachine(program^, XMLform.parse(data_xml))


def main() raises:
    print("mxlang XRule library + params")
    var t = Tally()

    var s1 = List[XMLform]()
    s1.append(
        XMLform.parse(
            "<SEQ name='main'><CALL rule='double' into='r'>"
            "<ARG name='n'><NUM>3</NUM></ARG></CALL></SEQ>"
        )
    )
    s1.append(
        XMLform.parse(
            "<xrules><xrule name='double' params='n'>"
            "<RETURN><MUL><GET path='n'/><NUM>2</NUM></MUL></RETURN>"
            "</xrule></xrules>"
        )
    )
    var m1 = machine(s1^)
    m1.run()
    t.check("xrule call DONE", m1.status == STATUS_DONE)
    t.eq("xrule result", val(m1.data(), "r"), "6")

    var s2 = List[XMLform]()
    s2.append(
        XMLform.parse("<SEQ name='main'><CALL rule='needs'/></SEQ>")
    )
    s2.append(
        XMLform.parse(
            "<xrules><xrule name='needs' params='a'>"
            "<RETURN><GET path='a'/></RETURN></xrule></xrules>"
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
            "</SET></task></workflow>"
        )
    )
    s3.append(
        XMLform.parse(
            "<xrules><xrule name='jump'><next to='done'/></xrule></xrules>"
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
            "<xrules><xrule name='dup'/><xrule name='dup'/></xrules>"
        )
    )
    var dup_rejected = False
    try:
        _ = TargetProgram(s4^, embedding_registry())
    except e:
        dup_rejected = String(e).find("duplicate") >= 0
    t.check("duplicate xrule rejected", dup_rejected)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_xrule failed")
