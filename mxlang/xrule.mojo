# `mxlang::XRule`: the xrules provider tag set (target kernel).
#
# `<xrules>` is a library unit; each `<xrule name=... params=...>` is a callable
# symbol resolved by `CALL`. `XRule` owns its own tags, parameter validation, and
# symbol collection; the kernel knows none of it.
from mxtree import XMLform

from .activation import Activation
from .common import x_attr, x_child, x_count, x_tag
from .directive import DIRECTIVE_DONE, Directive
from .op_spec import OpSpec
from .registry import Registry
from .seq import seq_enter, seq_exec, seq_resume
from .tag_ctx import TagCtx
from .unit import Symbol, Unit


def xrules_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_DONE)


def xrule_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return seq_exec(ctx, act, node)


def xrule_enter(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var name = x_attr(node, "name", "")
    var params = x_attr(node, "params", "")
    if params.byte_length() > 0:
        for part in params.split(" "):
            var param = String(String(part).strip())
            if param.byte_length() == 0:
                continue
            if not ctx.lookup_scope(param):
                raise Error(
                    "static: xrule '" + name + "' missing ARG '" + param + "'"
                )
    return seq_enter(ctx, act, node)


def xrule_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return seq_resume(ctx, act, node)


def xrule_symbols(unit: Unit, unit_idx: Int) raises -> List[Symbol]:
    var out = List[Symbol]()
    for i in range(x_count(unit.tree)):
        var child = x_child(unit.tree, i)
        if x_tag(child) != "xrule":
            continue
        var name = x_attr(child, "name", "")
        if name.byte_length() == 0:
            raise Error("static: xrule needs a name")
        out.append(Symbol(name, "xrule", unit_idx, child.nodeId()))
    return out^


struct XRule:
    @staticmethod
    def register(mut reg: Registry):
        reg.register_op(
            OpSpec("xrules", "", "xrule*", exec=xrules_exec, symbols=xrule_symbols)
        )
        reg.register_op(
            OpSpec(
                "xrule",
                "name params",
                "S*",
                exec=xrule_exec,
                enter=xrule_enter,
                resume=xrule_resume,
            )
        )
