# `mxlang::target_invoke`: `INVOKE_STATIC` on the target kernel.
#
# Pure natives run inline; effectful natives are rejected until the target has
# a host effect resolver. Capabilities are checked against the frozen allow
# mask. The native table is host-provided; `mxlang` does no I/O itself.
from mxtree import XMLform

from .activation import Activation
from .common import data_limits, x_attr, x_child, x_count
from .directive import DIRECTIVE_DONE, DIRECTIVE_YIELD, Directive
from .capability import caps_allows
from .native_ctx import NativeCtx
from .tag_ctx import TagCtx


def target_invoke_static_validate(mut ctx: TagCtx, node: XMLform) raises:
    var name = x_attr(node, "name", "")
    if name.byte_length() == 0:
        raise Error("static: INVOKE_STATIC missing 'name'")
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: INVOKE_STATIC missing 'into'")
    var has_from = x_attr(node, "from", "").byte_length() > 0
    var has_expr = x_count(node) > 0
    if has_from and has_expr:
        raise Error("static: INVOKE_STATIC cannot combine from and expression")
    if not has_from and not has_expr:
        raise Error("static: INVOKE_STATIC needs an expression or from")
    var natives = ctx.invokable()
    var id: Int
    try:
        id = natives.bind(name)
    except:
        raise Error("static: unknown invokable '" + name + "'")
    if not caps_allows(natives.caps(id), ctx.allowed_caps):
        raise Error(
            "static: invokable '" + name + "' needs undeclared capabilities"
        )


def _payload(mut ctx: TagCtx, node: XMLform) raises -> XMLform:
    var from_path = x_attr(node, "from", "")
    if from_path.byte_length() > 0:
        var found = ctx.read(from_path)
        if not found:
            raise Error("path: undefined path '" + from_path + "'")
        return found.value().clone()
    var text = ctx.eval(x_child(node, 0)).canonical()
    try:
        return XMLform.parse(text.copy(), data_limits())
    except:
        raise Error("type: invoke payload is not a single XML document")


def target_invoke_static_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var name = x_attr(node, "name", "")
    var natives = ctx.invokable()
    var id = natives.bind(name)
    if not caps_allows(natives.caps(id), ctx.allowed_caps):
        raise Error("denied: invokable '" + name + "' is not allowed")
    var input = _payload(ctx, node)
    if natives.effect(id):
        act.s0 = 1
        var request = XMLform("invoke")
        _ = request.setAttribute("id", String(id))
        _ = request.setAttribute("name", name)
        var body = request.addElement("in")
        _ = body.setText(input.toString())
        ctx.emit(ctx.effect_kind("invoke"), request)
        return Directive(DIRECTIVE_YIELD)
    var output = XMLform("out")
    natives.invoke(id, input, output, NativeCtx("."))
    ctx.write(x_attr(node, "into", ""), output)
    return Directive(DIRECTIVE_DONE)


def target_invoke_static_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    if act.s0 == 1:
        act.s0 = 0
        var result = ctx.result()
        var into = x_attr(node, "into", "")
        if result.is_tree():
            ctx.write(into, result.tree.value().copy())
        else:
            var box = XMLform("v")
            _ = box.setText(result.value.canonical())
            ctx.write(into, box)
    return Directive(DIRECTIVE_DONE)
