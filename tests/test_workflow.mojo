# `mxlang::Workflow`: task graph with `next` edges on the target kernel.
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


def run(
    src: String,
    data_xml: String = "<data/>",
) raises -> Machine:
    return Machine(
        XMLform.parse(src),
        XMLform.parse(data_xml),
        embedding_registry(),
    )


def main() raises:
    print("mxlang Workflow task graph")
    var t = Tally()

    var m1 = run(
        "<workflow name='wf' entry='start'>"
        "<task name='start'><SET path='trace'><TEXT>a</TEXT></SET>"
        "<next to='mid'/></task>"
        "<task name='mid'><SET path='trace'><CONCAT><GET path='trace'/>"
        "<TEXT>b</TEXT></CONCAT></SET></task>"
        "</workflow>"
    )
    m1.run()
    t.check("basic DONE", m1.status == STATUS_DONE)
    t.eq("basic chain", val(m1.data(), "trace"), "ab")

    var m2 = run(
        "<workflow entry='start'>"
        "<task name='start'><next to='route'/></task>"
        "<task name='route'><IF><EXISTS path='ok'/>"
        "<THEN><next to='yes'/></THEN><ELSE><next to='no'/></ELSE></IF></task>"
        "<task name='yes'><SET path='answer'><TEXT>yes</TEXT></SET></task>"
        "<task name='no'><SET path='answer'><TEXT>no</TEXT></SET></task>"
        "</workflow>",
        "<data><ok/></data>",
    )
    m2.run()
    t.eq("conditional edge", val(m2.data(), "answer"), "yes")

    var m3 = run(
        "<workflow entry='start'>"
        "<task name='start'><next to='done'/>"
        "<SET path='skipped'><TEXT>no</TEXT></SET></task>"
        "<task name='done'><SET path='route'><TEXT>done</TEXT></SET></task>"
        "</workflow>"
    )
    m3.run()
    t.eq("next jumps immediately", val(m3.data(), "skipped"), "<missing>")
    t.eq("next target ran", val(m3.data(), "route"), "done")

    var m4 = run(
        "<workflow><task name='start'><SET path='which'><TEXT>start</TEXT>"
        "</SET></task><task name='second'><SET path='which'><TEXT>second</TEXT>"
        "</SET></task></workflow>"
    )
    m4.run()
    t.eq("default entry is the start task", val(m4.data(), "which"), "start")

    var m4b = run(
        "<workflow><task name='first'><SET path='which'><TEXT>first</TEXT>"
        "</SET></task><task name='second'><SET path='which'><TEXT>second</TEXT>"
        "</SET></task></workflow>"
    )
    m4b.run()
    t.eq(
        "multiple tasks without entry fault",
        m4b.fault_code(),
        "static",
    )

    var m5 = run(
        "<workflow entry='second'><task name='first'><SET path='which'>"
        "<TEXT>first</TEXT></SET></task><task name='second'><SET path='which'>"
        "<TEXT>second</TEXT></SET></task></workflow>"
    )
    m5.run()
    t.eq("explicit entry", val(m5.data(), "which"), "second")

    var m6 = run(
        "<workflow entry='loop'><task name='loop'>"
        "<SET path='n'><ADD><GET path='n'/><NUM>1</NUM></ADD></SET>"
        "<IF><LT><GET path='n'/><NUM>4</NUM></LT>"
        "<THEN><next to='loop'/></THEN></IF></task></workflow>",
        "<data><n>0</n></data>",
    )
    m6.run()
    t.check("cycle DONE", m6.status == STATUS_DONE)
    t.eq("cycle count", val(m6.data(), "n"), "4")

    var m7 = run(
        "<workflow entry='start'><task name='start'>"
        "<TRY><BODY><next to='done'/></BODY>"
        "<FINALLY><SET path='fin'><TEXT>yes</TEXT></SET></FINALLY></TRY>"
        "</task><task name='done'><SET path='route'><TEXT>done</TEXT></SET>"
        "</task></workflow>"
    )
    m7.run()
    t.eq("finally runs before jump", val(m7.data(), "fin"), "yes")
    t.eq("jump after finally", val(m7.data(), "route"), "done")

    var m8 = run(
        "<workflow><task name='a'/><task name='a'/></workflow>"
    )
    m8.run()
    t.check("duplicate task faults", m8.status == STATUS_FAULTED)
    t.check("duplicate task code", m8.fault_code() == "static")

    var m9 = run(
        "<workflow><task name='a'><next to='missing'/></task></workflow>"
    )
    m9.run()
    t.check("unknown target faults", m9.status == STATUS_FAULTED)
    t.check("unknown target code", m9.fault_code() == "path")

    var m10 = run("<next to='x'/>")
    m10.run()
    t.check("next outside workflow faults", m10.status == STATUS_FAULTED)
    t.check("next outside code", m10.fault_code() == "state")

    var nested = List[XMLform]()
    nested.append(
        XMLform.parse(
            "<workflow name='outer' entry='start'><task name='start'>"
            "<CALL rule='inner'/>"
            "<SET path='after'><TEXT>yes</TEXT></SET></task></workflow>"
        )
    )
    nested.append(
        XMLform.parse(
            "<workflow name='inner' entry='a'><task name='a'>"
            "<SET path='inner'><TEXT>1</TEXT></SET><next to='b'/></task>"
            "<task name='b'><SET path='inner2'><TEXT>2</TEXT></SET></task>"
            "</workflow>"
        )
    )
    var nested_program = Program(nested^, embedding_registry())
    var m11 = Machine(nested_program^, XMLform("data"))
    m11.run()
    t.check("nested workflow DONE", m11.status == STATUS_DONE)
    t.eq("nested workflow inner", val(m11.data(), "inner"), "1")
    t.eq("nested workflow inner jump", val(m11.data(), "inner2"), "2")
    t.eq("nested workflow joins back", val(m11.data(), "after"), "yes")

    var m12 = run(
        "<workflow entry='start'><task name='start'>"
        "<task name='nested'><SET path='x'><TEXT>1</TEXT></SET></task>"
        "</task></workflow>"
    )
    m12.run()
    t.check("nested task faults", m12.status == STATUS_FAULTED)
    t.check("nested task code", m12.fault_code() == "static")

    var m13 = run(
        "<workflow entry='start'><task name='start'><TRY>"
        "<BODY><next to='a'/></BODY>"
        "<FINALLY><next to='b'/></FINALLY></TRY></task>"
        "<task name='a'/><task name='b'/></workflow>"
    )
    m13.run()
    t.check("multiple next faults", m13.status == STATUS_FAULTED)
    t.check("multiple next code", m13.fault_code() == "state")


    var m14 = run(
        "<workflow name='block'><SET path='x'><NUM>1</NUM></SET>"
        "<PRINT><GET path='x'/></PRINT></workflow>"
    )
    m14.run()
    t.check("block workflow DONE", m14.status == STATUS_DONE)
    t.eq("block workflow set", val(m14.data(), "x"), "1")
    t.eq("block workflow print", m14.output_text(), "1")

    var m15 = run(
        "<workflow name='block'><SET path='x'><NUM>1</NUM></SET>"
        "<RETURN><TEXT>early</TEXT></RETURN>"
        "<SET path='y'><NUM>2</NUM></SET></workflow>"
    )
    m15.run()
    t.check("block return DONE", m15.status == STATUS_DONE)
    t.eq("block return value", m15.result().canonical(), "early")
    t.eq("block return stops", val(m15.data(), "y"), "<missing>")


    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_workflow failed")
