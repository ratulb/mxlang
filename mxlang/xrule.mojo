# `mxlang::XRule`: the xrule provider tag set (target kernel).
#
# `<xrule name=... params=...>` is a callable declaration and may appear
# anywhere in a unit, mixed with statements and expressions. There is no
# `<xrules>` wrapper. `XRule` owns parameter validation and symbol collection;
# the kernel knows none of it. A declaration encountered on an execution path is
# a no-op; the same node runs its body only when `CALL` enters it.
from mxtree import XMLform

from .activation import Activation
from .callable import CALL_ENTRY_SLOT
from .common import x_attr, x_child, x_count, x_tag
from .directive import DIRECTIVE_DONE, DIRECTIVE_PASS, Directive
from .op_spec import OpSpec
from .registry import Registry
from .seq import seq_enter, seq_exec, seq_resume
from .tag_ctx import TagCtx
from .unit import Symbol, Unit


def xrule_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var marker = ctx.lookup_scope(CALL_ENTRY_SLOT)
    if not marker or marker.value().as_int() != act.node:
        return Directive(DIRECTIVE_DONE)
    return seq_exec(ctx, act, node)


def _xrule_restore(mut ctx: TagCtx, mut act: Activation) raises:
    if act.s1 >= 0:
        ctx.data = ctx.blob(act.s1)
        ctx.drop_blob(act.s1)
        act.s1 = -1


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
    var saved = ctx.data.copy()
    act.s1 = ctx.push_blob(saved)
    ctx.data = XMLform("data")
    return seq_enter(ctx, act, node)


def xrule_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var d = seq_resume(ctx, act, node)
    if d.code == DIRECTIVE_DONE:
        _xrule_restore(ctx, act)
    return d^


def xrule_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = node
    _ = kind
    _xrule_restore(ctx, act)
    return Directive(DIRECTIVE_PASS)


def _collect(node: XMLform, unit_idx: Int, mut out: List[Symbol]) raises:
    var pending = List[XMLform]()
    pending.append(node.copy())
    while len(pending) > 0:
        var current = pending.pop()
        if x_tag(current) == "xrule":
            var name = x_attr(current, "name", "")
            if name.byte_length() == 0:
                raise Error("static: xrule needs a name")
            out.append(Symbol(name, "xrule", unit_idx, current.nodeId()))
        var children = List[XMLform]()
        for child in current.children():
            children.append(child.copy())
        var i = len(children) - 1
        while i >= 0:
            pending.append(children[i].copy())
            i -= 1


def xrule_symbols(unit: Unit, unit_idx: Int) raises -> List[Symbol]:
    var out = List[Symbol]()
    _collect(unit.tree, unit_idx, out)
    return out^


struct XRule:
    @staticmethod
    def register(mut reg: Registry):
        reg.set_provider("xrule", "1")
        reg.register_symbol_source(xrule_symbols)
        reg.register_op(
            OpSpec(
                "xrule",
                "name params",
                "S*",
                exec=xrule_exec,
                enter=xrule_enter,
                resume=xrule_resume,
                unwind=xrule_unwind,
            )
        )
