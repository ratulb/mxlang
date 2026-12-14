# `mxlang::extensions::ToolInvokeTags`: dynamic tool invocation
# (extension, not kernel), step 3c.
#
# `<INVOKE_TOOL into=>` invokes a native chosen at runtime (the tool
# the model named), which INVOKE_STATIC cannot express:
#
#   <INVOKE_TOOL into="out">
#     <NAME><GET path="call/name"/></NAME>
#     <ARGS><GET path="call/arguments"/></ARGS>
#   </INVOKE_TOOL>
#
# The tag stays pure: it evaluates the name and the arguments JSON
# text from scope and emits an `invoke` effect marked `tool="1"`.
# §4 pre-checks (allowed-set membership, JSON shape, schema
# validation, JSON->XML argument conversion, native binding) are the
# host's job at dispatch, before journal intent is recorded; their
# rejections resume here as a `<tool_error>` tree. Catchable invoke
# faults (timeout/provider) resume into TRY/CATCH via the kernel's
# ordinary invoke fault path. No registry of tools lives here: the
# tag knows vocabulary only, like DbTags.

from mxtree import XMLform

from ..activation import Activation
from ..common import x_attr, x_child, x_count, x_tag, x_text
from ..directive import DIRECTIVE_DONE, DIRECTIVE_YIELD, Directive
from ..op_spec import OpSpec
from ..registry import Registry
from ..tag_ctx import TagCtx


comptime INVOKE_EFFECT = "invoke"


def _child(node: XMLform, tag: String) raises -> Optional[XMLform]:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == tag:
            return Optional[XMLform](child.copy())
    return Optional[XMLform]()


def _eval_required(
    mut ctx: TagCtx, node: XMLform, tag: String
) raises -> String:
    var wrapper = _child(node, tag)
    if not wrapper:
        raise Error("static: <INVOKE_TOOL> needs <" + tag + ">")
    var inner = wrapper.value().copy()
    if x_count(inner) == 1:
        return ctx.eval(x_child(inner, 0)).canonical()
    if x_count(inner) == 0:
        return x_text(inner)
    raise Error("static: <INVOKE_TOOL><" + tag + "> needs one expression")


def tool_invoke_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(INVOKE_EFFECT)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: INVOKE_TOOL missing 'into'")
    for i in range(x_count(node)):
        var tag = x_tag(x_child(node, i))
        if tag != "NAME" and tag != "ARGS":
            raise Error("static: unexpected <" + tag + "> in <INVOKE_TOOL>")
    if not _child(node, "NAME"):
        raise Error("static: INVOKE_TOOL needs <NAME>")
    if not _child(node, "ARGS"):
        raise Error("static: INVOKE_TOOL needs <ARGS>")


def tool_invoke_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var name = _eval_required(ctx, node, "NAME")
    var args = _eval_required(ctx, node, "ARGS")
    var request = XMLform("invoke")
    _ = request.setAttribute("name", name.copy())
    _ = request.setAttribute("tool", "1")
    var body = request.addElement("in")
    _ = body.setText(args.copy())
    ctx.emit(ctx.effect_kind(INVOKE_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def tool_invoke_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var result = ctx.result()
    var into = x_attr(node, "into", "")
    if result.is_tree():
        ctx.write(into, result.tree.value().copy())
    else:
        var box = XMLform("v")
        _ = box.setText(result.value.canonical())
        ctx.write(into, box)
    return Directive(DIRECTIVE_DONE)


struct ToolInvokeTags:
    @staticmethod
    def register(mut reg: Registry) raises:
        reg.set_provider("tool-invoke", "1")
        _ = reg.register_effect(INVOKE_EFFECT)
        reg.register_op(
            OpSpec(
                "INVOKE_TOOL",
                "into",
                "NAME ARGS",
                validate=tool_invoke_validate,
                exec=tool_invoke_exec,
                resume=tool_invoke_resume,
            )
        )
