from std.os import getenv

from mxtree import XMLform, valid_text, parse_json, stringify_json
from .common import x_tag
from .invokables import Invokable
from .native_ctx import NativeCtx
from .paths import replace_root_contents


def native_child(input: XMLform, tag: String) raises -> String:
    if x_tag(input) == tag:
        return input.text()
    for child in input.children():
        if x_tag(child) == tag:
            return child.text()
    raise Error("native: missing '<" + tag + ">' in $in")


def native_optional_child(input: XMLform, tag: String, default: String) raises -> String:
    for child in input.children():
        if x_tag(child) == tag:
            return child.text()
    return default


def native_value(output: XMLform, text: String) raises:
    _ = output.setText(text)


def native_result(output: XMLform, text: String) raises:
    var wrapped = XMLform("result", text=text)
    _ = output.setText(wrapped.toString())


def native_tree(output: XMLform, tree: XMLform) raises:
    replace_root_contents(output, tree)


struct XmlParse(Invokable):
    comptime NAME: StaticString = "Xml.parse"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = False

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        var doc = XMLform.parse(native_child(input, "text"))
        native_value(output, doc.toString())


struct XmlSerialize(Invokable):
    comptime NAME: StaticString = "Xml.serialize"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = False

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        var doc = XMLform.parse(native_child(input, "text"))
        native_result(output, doc.toString())


struct FsRead(Invokable):
    comptime NAME: StaticString = "Fs.read"
    comptime CAPS: StaticString = "read"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        var path = ctx.resolve_existing(native_child(input, "path"))
        var bytes: List[UInt8]
        with open(path, "r") as handle:
            bytes = handle.read_bytes()
        if len(bytes) > ctx.max_read_bytes:
            raise Error("limit: Fs.read result too large")
        if not valid_text(Span(bytes)):
            raise Error("native: Fs.read input is not text")
        native_result(output, String(unsafe_from_utf8=Span(bytes)))


struct FsWrite(Invokable):
    comptime NAME: StaticString = "Fs.write"
    comptime CAPS: StaticString = "write"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        var path = ctx.resolve_writable(native_child(input, "path"))
        var text = native_child(input, "text")
        with open(path, "w") as handle:
            _ = handle.write(text)
        native_result(output, "ok")


struct FsExists(Invokable):
    comptime NAME: StaticString = "Fs.exists"
    comptime CAPS: StaticString = "read"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        if ctx.exists(native_child(input, "path")):
            native_result(output, "true")
        else:
            native_result(output, "false")


struct EnvGet(Invokable):
    comptime NAME: StaticString = "Env.get"
    comptime CAPS: StaticString = "read"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        var name = native_child(input, "name")
        var default = native_optional_child(input, "default", "")
        native_result(output, getenv(name, default))


struct RandInt(Invokable):
    comptime NAME: StaticString = "Rand.int"
    comptime CAPS: StaticString = "read"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        var seed = atol(native_child(input, "seed"))
        var low = atol(native_child(input, "low"))
        var high = atol(native_child(input, "high"))
        if high < low:
            raise Error("native: Rand.int high must not be below low")
        var span = high - low + 1
        var value = ((seed * 1103515245) + 12345) % span
        native_result(output, String(low + value))


struct JsonParse(Invokable):
    comptime NAME: StaticString = "Json.parse"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = False

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        native_tree(output, parse_json(native_child(input, "text")))


struct JsonStringify(Invokable):
    comptime NAME: StaticString = "Json.stringify"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = False

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        native_value(output, stringify_json(input))


struct Echo(Invokable):
    comptime NAME: StaticString = "Echo"
    comptime CAPS: StaticString = "pure"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = ctx
        var mode = native_optional_child(input, "mode", "")
        if mode.byte_length() == 0:
            native_value(output, input.toString())
            return
        if mode == "fail":
            raise Error("native: flaky tool failed")
        native_result(output, "ok")
