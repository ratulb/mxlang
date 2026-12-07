# `mxlang::Workflow`: the workflow provider tag set (target kernel).
#
# A workflow is a flat set of named `task` blocks plus an entry. There are no
# `start`/`node`/`decision`/`end` kinds: a decision is a task whose body has an
# `IF` and `next` edges, and a task with no `next` ends the workflow. `next to=`
# is a goto; `CALL` is the only thing that joins back.
#
# Runtime state lives in a workflow-owned scope: one binding per task name
# (`task:<name>` -> node id), a `__workflow__` marker, and `__next__` for the
# in-flight jump. `next` raises a provider-owned unwind kind that the workflow
# driver catches, so the kernel needs no graph concept.
from mxtree import XMLform

from .activation import Activation
from .common import x_attr, x_child, x_count, x_tag
from .directive import (
    DIRECTIVE_DONE,
    DIRECTIVE_PASS,
    DIRECTIVE_PUSH,
    DIRECTIVE_RAISE,
    DIRECTIVE_STAY,
    Directive,
)
from .numbers import Value
from .op_spec import OpSpec
from .registry import Registry
from .seq import seq_enter, seq_exec, seq_resume
from .tag_ctx import TagCtx


comptime UNWIND_NEXT = 16
comptime TASK_PREFIX = "task:"
comptime WORKFLOW_MARKER = "__workflow__"
comptime NEXT_SLOT = "__next__"


def workflow_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_STAY)


def _workflow_block_step(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    while act.cursor < x_count(node):
        var child = x_child(node, act.cursor)
        act.cursor += 1
        return Directive(DIRECTIVE_PUSH, child.nodeId())
    if act.s0 > 0:
        ctx.close_scope(act.s0)
        act.s0 = 0
        act.scope = 0
    return Directive(DIRECTIVE_DONE)


def workflow_enter(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var scope = ctx.open_scope()
    act.s0 = scope
    act.scope = scope
    ctx.scope = scope
    ctx.bind_scope(scope, WORKFLOW_MARKER, Value.from_int(scope))
    ctx.bind_scope(scope, NEXT_SLOT, Value.from_int(-1))
    var entry = x_attr(node, "entry", "")
    var target = -1
    var first = -1
    var start_task = -1
    var names = List[String]()
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) != "task":
            continue
        var name = x_attr(child, "name", "")
        if name.byte_length() == 0:
            raise Error("static: task needs a name")
        for j in range(len(names)):
            if names[j] == name:
                raise Error("static: duplicate task name '" + name + "'")
        names.append(name)
        if first < 0:
            first = child.nodeId()
        if name == String("start"):
            start_task = child.nodeId()
        ctx.bind_scope(scope, TASK_PREFIX + name, Value.from_int(child.nodeId()))
        if name == entry:
            target = child.nodeId()
    if len(names) == 0:
        act.s1 = 1
        act.cursor = 0
        return _workflow_block_step(ctx, act, node)
    if entry.byte_length() == 0:
        if start_task >= 0:
            target = start_task
        elif len(names) == 1:
            target = first
        else:
            raise Error("static: multiple tasks need entry")
    elif target < 0:
        raise Error("static: entry task '" + entry + "' does not exist")
    return Directive(DIRECTIVE_PUSH, target)


def workflow_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    if act.s1 == 1:
        return _workflow_block_step(ctx, act, node)
    if act.s0 > 0:
        ctx.close_scope(act.s0)
        act.s0 = 0
        act.scope = 0
    return Directive(DIRECTIVE_DONE)


def workflow_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = node
    if kind == UNWIND_NEXT:
        var pending = ctx.lookup_scope(NEXT_SLOT)
        if not pending or pending.value().as_int() < 0:
            raise Error("state: NEXT without a target")
        var target = pending.value().as_int()
        ctx.bind_scope(act.s0, NEXT_SLOT, Value.from_int(-1))
        return Directive(DIRECTIVE_PUSH, target)
    if act.s0 > 0:
        ctx.close_scope(act.s0)
        act.s0 = 0
        act.scope = 0
    return Directive(DIRECTIVE_PASS)


def task_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return seq_exec(ctx, act, node)


def task_enter(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var parent = node.parent()
    if not parent or x_tag(parent.value()) != "workflow":
        raise Error("static: task must be a direct child of workflow")
    return seq_enter(ctx, act, node)


def task_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return seq_resume(ctx, act, node)


def next_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var to = x_attr(node, "to", "")
    if to.byte_length() == 0:
        raise Error("static: NEXT missing 'to'")
    var marker = ctx.lookup_scope(WORKFLOW_MARKER)
    if not marker:
        raise Error("state: NEXT outside a workflow")
    var scope = marker.value().as_int()
    var target = ctx.lookup_scope(TASK_PREFIX + to)
    if not target:
        raise Error("path: unknown task '" + to + "'")
    var pending = ctx.lookup_scope(NEXT_SLOT)
    if pending and pending.value().as_int() >= 0:
        raise Error("state: multiple NEXT")
    ctx.bind_scope(scope, NEXT_SLOT, Value.from_int(target.value().as_int()))
    return Directive(DIRECTIVE_RAISE, UNWIND_NEXT)


struct Workflow:
    @staticmethod
    def register(mut reg: Registry):
        reg.set_provider("workflow", "1")
        reg.register_op(
            OpSpec(
                "workflow",
                "name version entry",
                "task*",
                exec=workflow_exec,
                enter=workflow_enter,
                resume=workflow_resume,
                unwind=workflow_unwind,
            )
        )
        reg.register_op(
            OpSpec(
                "task",
                "name",
                "S*",
                exec=task_exec,
                enter=task_enter,
                resume=task_resume,
            )
        )
        reg.register_op(OpSpec("next", "to", "", exec=next_exec))
