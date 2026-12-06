# `mxlang::XmlTags`: XML view pipelines over mxtree.XML.
from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_FAULTED,
    Machine,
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


comptime DOC = (
    "<data><root><item id='1'>a</item><group><item id='2'>b</item></group>"
    "<item id='3'>c</item></root></data>"
)


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def run(body: String, data_xml: String = DOC) raises -> XMLform:
    var m = Machine(
        XMLform.parse("<SEQ>" + body + "</SEQ>"),
        XMLform.parse(data_xml),
        embedding_registry(),
    )
    m.run()
    return m.data()


def load_fails(body: String, needle: String) raises -> Bool:
    try:
        _ = Machine(
            XMLform.parse("<SEQ>" + body + "</SEQ>"),
            XMLform.parse(DOC),
            embedding_registry(),
        )
    except e:
        return needle in String(e)
    return False


def main() raises:
    print("mxlang XmlTags view pipelines")
    var t = Tally()

    var d = run("<XML from='root' into='v'><CHILDREN/></XML>"
                "<SET path='n'><COUNT path='v'/></SET>")
    t.eq("children count", val(d, "n"), "3")

    d = run("<XML from='root' into='v'><DESCENDANTS/></XML>"
            "<SET path='n'><COUNT path='v'/></SET>")
    t.eq("descendants count", val(d, "n"), "4")

    d = run("<XML from='root' into='v'><DESCENDANTS/><WHERE_TAG tag='item'/>"
            "<PARENTS/><DISTINCT/></XML><SET path='n'><COUNT path='v'/></SET>")
    t.eq("parents distinct", val(d, "n"), "2")

    d = run("<XML from='root' into='v'><SELECT path='group'/></XML>"
            "<SET path='n'><COUNT path='v'/></SET>")
    t.eq("select count", val(d, "n"), "1")

    d = run("<XML from='root' into='t'><DESCENDANTS/><WHERE_TAG tag='item'/>"
            "<WHERE_ATTR name='id' value='3'/><TEXTS/></XML>")
    t.eq("where attr + texts", val(d, "t"), "c")

    d = run("<XML from='root' into='t'><DESCENDANTS/><WHERE_TAG tag='item'/>"
            "<TEXTS sep=','/></XML>")
    t.eq("texts joined", val(d, "t"), "a,b,c")

    d = run("<XML from='root' into='t'><CHILDREN/><TAKE n='2'/><REV/>"
            "<TAGS sep='|'/></XML>")
    t.eq("take rev tags", val(d, "t"), "group|item")

    d = run("<XML from='root' into='t'><DESCENDANTS/><WHERE_TAG tag='item'/>"
            "<SORT_BY_ATTR name='id'/><ATTRS name='id' sep=','/></XML>")
    t.eq("sort by attr + attrs", val(d, "t"), "1,2,3")

    d = run("<XML from='root' into='v'><DESCENDANTS/><WHERE_TAG tag='item'/>"
            "<SKIP n='1'/></XML><SET path='n'><COUNT path='v'/></SET>")
    t.eq("skip count", val(d, "n"), "2")

    d = run("<XML from='root' into='v'><DESCENDANTS/>"
            "<WHERE_TEXT value='b'/></XML><SET path='n'><COUNT path='v'/></SET>")
    t.eq("where text count", val(d, "n"), "1")

    d = run("<XML from='root' into='v'><CHILDREN/><WITHOUT_ATTR name='id'/>"
            "</XML><SET path='n'><COUNT path='v'/></SET>")
    t.eq("without attr count", val(d, "n"), "1")

    t.check("missing from rejected", load_fails("<XML into='v'/>", "missing 'from'"))
    t.check("missing into rejected", load_fails("<XML from='root'/>", "missing 'into'"))
    t.check("unknown op rejected", load_fails(
        "<XML from='root' into='v'><NOPE/></XML>", "unknown XML op"
    ))
    t.check("terminal must be last", load_fails(
        "<XML from='root' into='v'><TEXTS/><CHILDREN/></XML>", "after terminal"
    ))

    var m = Machine(
        XMLform.parse("<SEQ><XML from='missing' into='v'><CHILDREN/></XML></SEQ>"),
        XMLform.parse(DOC),
        embedding_registry(),
    )
    m.run()
    t.check("missing source faults", m.status == STATUS_FAULTED)
    t.check("missing source code", m.fault_code() == "path")

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_xml_tags failed")
