# `mxlang::seq`: shared sequence-container handlers for provider tag sets.
#
# A sequence tag owns a block of children. `enter`/`resume` push one child at a
# time through `Activation.cursor`; `exec` only parks the activation so `enter`
# runs. Tags that behave like blocks (`BODY`, `THEN`, `task`, `xrule`, ...) reuse
# these instead of reimplementing the cursor.
from mxtree import XMLform

from .activation import Activation
from .common import x_child, x_count
from .directive import DIRECTIVE_DONE, DIRECTIVE_PUSH, DIRECTIVE_STAY, Directive
from .tag_ctx import TagCtx


def seq_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_STAY)


def seq_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    if act.cursor < x_count(node):
        var child = x_child(node, act.cursor)
        act.cursor += 1
        return Directive(DIRECTIVE_PUSH, child.nodeId())
    return Directive(DIRECTIVE_DONE)


def seq_enter(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    act.cursor = 0
    return seq_resume(ctx, act, node)
