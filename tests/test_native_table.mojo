# `mxlang::InvokableTable`: dense native entries, name index, freeze checks.
from mxtree import XMLform

from mxlang import (
    Echo,
    EnvGet,
    FsExists,
    FsRead,
    FsWrite,
    Invokable,
    InvokableTable,
    JsonParse,
    JsonStringify,
    NativeCtx,
    RandInt,
    Registry,
    XmlParse,
    XmlSerialize,
    all_capabilities,
    native_spec,
    standard_capabilities,
)


def _has(names: List[String], name: String) -> Bool:
    for n in names:
        if n == name:
            return True
    return False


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


struct Ping(Invokable):
    comptime NAME: StaticString = "Ping"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = False

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        _ = output.setText(input.text())


def register_provider_a(mut reg: Registry):
    reg.register_native[XmlParse]()
    reg.register_native[Echo]()


def register_provider_b(mut reg: Registry):
    reg.register_native[FsRead]()
    reg.register_native[Ping]()


def register_eleven(mut reg: Registry):
    reg.register_native[XmlParse]()
    reg.register_native[XmlSerialize]()
    reg.register_native[JsonParse]()
    reg.register_native[JsonStringify]()
    reg.register_native[FsRead]()
    reg.register_native[FsWrite]()
    reg.register_native[FsExists]()
    reg.register_native[EnvGet]()
    reg.register_native[RandInt]()
    reg.register_native[Echo]()
    reg.register_native[Ping]()


def main() raises:
    print("mxlang dense native table")
    var t = Tally()

    var single = InvokableTable(native_spec[Echo]())
    t.check("single entry dense id", len(single) == 1 and single.bind("Echo") == 0)
    t.check("entry name", single.name(0) == "Echo")
    t.check("entry caps", _has(single.caps(0), "pure"))
    t.check("entry effect flag", single.effect(0))

    var pure = InvokableTable(native_spec[XmlParse]())
    t.check("pure native effect flag", not pure.effect(pure.bind("Xml.parse")))

    var unknown = False
    try:
        _ = single.bind("Nope")
    except e:
        unknown = String(e).find("unknown name") >= 0
    t.check("unknown name rejected", unknown)

    var bad_id = False
    try:
        _ = single.caps(9)
    except e:
        bad_id = String(e).find("unknown id") >= 0
    t.check("unknown id rejected", bad_id)

    var invoke_table = InvokableTable(native_spec[XmlParse]())
    var id = invoke_table.bind("Xml.parse")
    var input = XMLform("in")
    var text = input.addElement("text")
    _ = text.setText("<x>1</x>")
    var output = XMLform("out")
    invoke_table.invoke(id, input, output, NativeCtx("."))
    t.check("invoke through table", output.text() == "<x>1</x>")

    var reg = Registry()
    reg.register_capabilities(standard_capabilities())
    register_provider_a(reg)
    register_provider_b(reg)
    var frozen = reg.freeze()
    var composed = frozen.native_table.copy()
    t.check("multi-provider entries", len(composed) == 4)
    t.check("provider a first id", composed.bind("Xml.parse") == 0)
    t.check("provider a second id", composed.bind("Echo") == 1)
    t.check("provider b first id", composed.bind("Fs.read") == 2)
    t.check("provider b second id", composed.bind("Ping") == 3)
    t.check(
        "composed caps", _has(composed.caps(composed.bind("Fs.read")), "read")
    )
    t.check("composed effect flag", composed.effect(composed.bind("Fs.read")))
    t.check("composed pure flag", not composed.effect(composed.bind("Ping")))

    var ping_input = XMLform("in", text="pong")
    var ping_output = XMLform("out")
    composed.invoke(composed.bind("Ping"), ping_input, ping_output, NativeCtx("."))
    t.check("composed invoke", ping_output.text() == "pong")

    var many = Registry()
    many.register_capabilities(standard_capabilities())
    register_eleven(many)
    var frozen_many = many.freeze()
    var eleven = frozen_many.native_table.copy()
    t.check("no ten-native ceiling", len(eleven) == 11)
    t.check("dense ids follow registration", eleven.bind("Ping") == 10)
    t.check("name index finds every id", eleven.bind("Xml.parse") == 0)
    t.check("name index finds late id", eleven.bind("Echo") == 9)

    var dup = Registry()
    dup.register_native[Echo]()
    dup.register_native[Echo]()
    var duplicate = False
    try:
        _ = dup.freeze()
    except e:
        duplicate = String(e).find("duplicate native name") >= 0
    t.check("duplicate native rejected at freeze", duplicate)

    var dup_mixed = Registry(
        InvokableTable(native_spec[Ping]()), all_capabilities()
    )
    dup_mixed.register_native[Ping]()
    var mixed_duplicate = False
    try:
        _ = dup_mixed.freeze()
    except e:
        mixed_duplicate = String(e).find("duplicate native name") >= 0
    t.check("duplicate across providers rejected", mixed_duplicate)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_native_table failed")
