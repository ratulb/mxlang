# `mxlang::extensions::DbTags`: DB provider tag set (extension, not kernel).
#
# `<GET_DOCUMENT into= found_into= rev_into= missing=skip|fault>` emits a `db`
# effect request and places the named result parts on resume:
#
#   <GET_DOCUMENT into="before" found_into="found" rev_into="rev">
#     <DOC><TEXT>customer</TEXT></DOC>
#     <KEY><TEXT>c1</TEXT></KEY>
#   </GET_DOCUMENT>
#
# The provider owns its tag, its capability bit, and its fault subcodes. It
# reaches runtime state only through `TagCtx`: the effect request leaves the
# machine and the host resolves it. No store, no context handle, no kernel edit.
from mxtree import XMLform

from ..activation import Activation
from ..capability import Capability, CapabilitySet, caps_allows, standard_capabilities
from ..common import x_attr, x_child, x_count, x_tag
from ..directive import DIRECTIVE_DONE, DIRECTIVE_YIELD, Directive
from ..effect_result import EffectPart
from ..op_spec import OpSpec
from ..registry import Registry
from ..tag_ctx import TagCtx


# Extension-owned capability bit. Bits >= 64 are extension space; the standard
# vocabulary (`capability.mojo`) is untouched.
comptime DB_READ_CAP = 64
comptime DB_EFFECT = "db"

# Extension-owned fault subcodes. The base code is always `native`.
comptime DB_SUBCODE_MISSING = "missing"
comptime DB_SUBCODE_INTEGRITY = "integrity"

comptime MISSING_SKIP = "skip"
comptime MISSING_FAULT = "fault"


def db_capabilities() -> CapabilitySet:
    var caps = standard_capabilities()
    caps.add(Capability("db-read", DB_READ_CAP))
    return caps^


def db_fault(subcode: String, message: String) raises:
    raise Error("native: " + subcode + ": " + message)


def _require_db_read(ctx: TagCtx) raises:
    if not caps_allows(DB_READ_CAP, ctx.allowed_caps):
        raise Error("denied: capability 'db-read' not granted")


def _wrapped(node: XMLform, tag: String) raises -> XMLform:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == tag:
            return child
    raise Error("static: <" + x_tag(node) + "> needs <" + tag + ">")


def _eval_one(mut ctx: TagCtx, wrapper: XMLform, what: String) raises -> String:
    if x_count(wrapper) != 1:
        raise Error("state: <" + what + "> needs one expression")
    return ctx.eval(x_child(wrapper, 0)).canonical()


def _write_value(mut ctx: TagCtx, path: String, text: String) raises:
    if path.byte_length() == 0:
        return
    var box = XMLform("v")
    _ = box.setText(text)
    ctx.write(path, box)


def _write_part(mut ctx: TagCtx, path: String, part: EffectPart) raises:
    if path.byte_length() == 0:
        return
    if part.is_tree():
        ctx.write(path, part.tree.value().copy())
    else:
        _write_value(ctx, path, part.value.canonical())


def db_get_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(DB_EFFECT)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: GET_DOCUMENT missing 'into'")
    var missing = x_attr(node, "missing", MISSING_SKIP)
    if missing != MISSING_SKIP and missing != MISSING_FAULT:
        raise Error("static: GET_DOCUMENT bad 'missing'")
    var doc = _wrapped(node, "DOC")
    var key = _wrapped(node, "KEY")
    if x_count(doc) != 1:
        raise Error("static: <DOC> needs one expression")
    if x_count(key) != 1:
        raise Error("static: <KEY> needs one expression")
    for i in range(x_count(node)):
        var tag = x_tag(x_child(node, i))
        if tag != "DOC" and tag != "KEY":
            raise Error("static: unexpected <" + tag + "> in <GET_DOCUMENT>")


def db_get_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_read(ctx)
    var doc = _eval_one(ctx, _wrapped(node, "DOC"), "DOC")
    var key = _eval_one(ctx, _wrapped(node, "KEY"), "KEY")
    var request = XMLform("db")
    _ = request.setAttribute("op", "get")
    _ = request.setAttribute("doc", doc)
    var key_node = request.addElement("key")
    _ = key_node.setText(key)
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_get_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var result = ctx.result()
    if not result.has_parts():
        raise Error(
            "native: " + DB_SUBCODE_INTEGRITY + ": GET_DOCUMENT expected named parts"
        )
    var found = String("true")
    var found_part = result.part("found")
    if found_part:
        found = found_part.value().value.canonical()
    var rev_part = result.part("rev")
    if rev_part:
        _write_value(
            ctx,
            x_attr(node, "rev_into", ""),
            rev_part.value().value.canonical(),
        )
    _write_value(ctx, x_attr(node, "found_into", ""), found)
    if found == "false":
        if x_attr(node, "missing", MISSING_SKIP) == MISSING_FAULT:
            db_fault(DB_SUBCODE_MISSING, "document not found")
        return Directive(DIRECTIVE_DONE)
    var doc_part = result.part("doc")
    if not doc_part:
        raise Error(
            "native: " + DB_SUBCODE_INTEGRITY + ": GET_DOCUMENT result has no 'doc' part"
        )
    _write_part(ctx, x_attr(node, "into", ""), doc_part.value())
    return Directive(DIRECTIVE_DONE)


struct DbTags:
    @staticmethod
    def register(mut reg: Registry):
        reg.set_provider("db", "1")
        _ = reg.register_effect(DB_EFFECT)
        reg.register_op(
            OpSpec(
                "GET_DOCUMENT",
                "into found_into rev_into missing",
                "DOC KEY",
                validate=db_get_validate,
                exec=db_get_exec,
                resume=db_get_resume,
            )
        )

    @staticmethod
    def registry() -> Registry:
        var reg = Registry()
        DbTags.register(reg)
        return reg^
