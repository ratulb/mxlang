# `mxlang::StdStatements`: the standard statement tag set.
#
# Each tag owns its handler and registration. The kernel loop
# (`activation_loop.mojo`) knows none of these names; provider tag sets compose
# through `Registry`.
from mxtree import XMLform

from .activation import Activation
from .callable import CALL_ENTRY_SLOT
from .common import x_attr, x_child, x_count, x_tag
from .fault import is_catchable
from .directive import (
    DIRECTIVE_DONE,
    DIRECTIVE_HALT,
    DIRECTIVE_PASS,
    DIRECTIVE_PUSH,
    DIRECTIVE_RAISE,
    DIRECTIVE_STAY,
    Directive,
)
from .numbers import Value
from .op_spec import OpSpec
from .paths import get_path, set_path
from .registry import Registry
from .seq import seq_exec, seq_resume
from .tag_ctx import TagCtx
from .target_invoke import (
    target_invoke_static_exec,
    target_invoke_static_resume,
    target_invoke_static_validate,
)
from .unwind import UNWIND_BREAK, UNWIND_CONTINUE, UNWIND_FAULT, UNWIND_RETURN


def _child_by_tag(node: XMLform, tag: String) raises -> Optional[XMLform]:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == tag:
            return Optional[XMLform](child)
    return Optional[XMLform]()


def target_if_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var cond = ctx.eval_bool(x_child(node, 0))
    var block = _child_by_tag(node, "ELSE")
    if cond:
        block = _child_by_tag(node, "THEN")
    if not block:
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PUSH, block.value().nodeId())


def target_if_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_DONE)


def _while_step(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    if not ctx.eval_bool(x_child(node, 0)):
        return Directive(DIRECTIVE_DONE)
    var body = _child_by_tag(node, "BODY")
    if not body:
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PUSH, body.value().nodeId())


def target_while_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_STAY)


def target_while_enter(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return _while_step(ctx, act, node)


def target_while_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return _while_step(ctx, act, node)


def target_while_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    if kind == UNWIND_BREAK:
        return Directive(DIRECTIVE_DONE)
    if kind == UNWIND_CONTINUE:
        return Directive(DIRECTIVE_STAY)
    return Directive(DIRECTIVE_PASS)


def target_break_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_RAISE, UNWIND_BREAK)


def target_continue_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_RAISE, UNWIND_CONTINUE)


def _loop_unwind(kind: Int) -> Directive:
    if kind == UNWIND_BREAK:
        return Directive(DIRECTIVE_DONE)
    if kind == UNWIND_CONTINUE:
        return Directive(DIRECTIVE_STAY)
    return Directive(DIRECTIVE_PASS)


def _for_write_var(mut ctx: TagCtx, node: XMLform, value: Int) raises:
    var box = XMLform("v")
    _ = box.setText(String(value))
    ctx.write(x_attr(node, "var", ""), box)


def target_for_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var frm = _child_by_tag(node, "FROM")
    var to = _child_by_tag(node, "TO")
    if not frm or not to:
        raise Error("mxlang::FOR needs FROM and TO")
    var lo = ctx.eval_int(x_child(frm.value(), 0))
    var hi = ctx.eval_int(x_child(to.value(), 0))
    if lo > hi:
        return Directive(DIRECTIVE_DONE)
    act.s0 = lo
    act.s1 = hi
    _for_write_var(ctx, node, lo)
    return Directive(DIRECTIVE_STAY)


def target_for_enter(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    var body = _child_by_tag(node, "BODY")
    if not body:
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PUSH, body.value().nodeId())


def target_for_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    act.s0 += 1
    if act.s0 > act.s1:
        return Directive(DIRECTIVE_DONE)
    _for_write_var(ctx, node, act.s0)
    return target_for_enter(ctx, act, node)


def target_for_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return _loop_unwind(kind)


def _foreach_write_var(
    mut ctx: TagCtx, node: XMLform, index: Int, snapshot: XMLform
) raises -> Bool:
    if index < 0 or index >= len(snapshot):
        return False
    ctx.write(x_attr(node, "var", ""), snapshot.child(index))
    return True


def target_foreach_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var path = x_attr(node, "path", "")
    var source = ctx.read(path)
    if not source:
        raise Error("path: undefined path '" + path + "'")
    var count = len(source.value())
    if count == 0:
        return Directive(DIRECTIVE_DONE)
    act.s0 = 0
    act.s1 = count - 1
    act.s2 = ctx.push_blob(source.value())
    _ = _foreach_write_var(ctx, node, 0, ctx.blob(act.s2))
    return Directive(DIRECTIVE_STAY)


def target_foreach_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    act.s0 += 1
    if act.s0 > act.s1:
        ctx.drop_blob(act.s2)
        return Directive(DIRECTIVE_DONE)
    if not _foreach_write_var(ctx, node, act.s0, ctx.blob(act.s2)):
        ctx.drop_blob(act.s2)
        return Directive(DIRECTIVE_DONE)
    var body = _child_by_tag(node, "BODY")
    if not body:
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PUSH, body.value().nodeId())


def _try_finally(node: XMLform) raises -> Optional[XMLform]:
    return _child_by_tag(node, "FINALLY")


def _try_catch(node: XMLform, code: String, subcode: String) raises -> Optional[XMLform]:
    for i in range(x_count(node)):
        var c = x_child(node, i)
        if x_tag(c) != "CATCH":
            continue
        var wanted = x_attr(c, "code", "")
        if wanted.byte_length() > 0 and wanted != "*" and wanted != code:
            continue
        var sub = x_attr(c, "subcode", "")
        if sub.byte_length() > 0 and sub != subcode:
            continue
        return Optional[XMLform](c)
    return Optional[XMLform]()


def _try_run_finally(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    var fin = _try_finally(node)
    if fin and act.s1 == 0:
        act.s1 = 1
        return Directive(DIRECTIVE_PUSH, fin.value().nodeId())
    act.s1 = 0
    if act.s2 >= 0:
        var kind = act.s2
        act.s2 = -1
        return Directive(DIRECTIVE_RAISE, kind)
    return Directive(DIRECTIVE_DONE)


def target_try_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = node
    act.s0 = 0
    act.s1 = 0
    act.s2 = -1
    return Directive(DIRECTIVE_STAY)


def target_try_enter(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    var body = _child_by_tag(node, "BODY")
    if not body:
        raise Error("state: TRY needs BODY")
    return Directive(DIRECTIVE_PUSH, body.value().nodeId())


def target_try_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    if act.s0 == 2:
        return _try_run_finally(ctx, act, node)
    act.s0 = 2
    return _try_run_finally(ctx, act, node)


def target_try_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    if act.s0 == 2:
        return Directive(DIRECTIVE_PASS)
    if kind == UNWIND_FAULT and act.s0 == 0:
        var caught = _try_catch(node, ctx.fault_code, ctx.fault_subcode)
        if caught:
            act.s0 = 1
            return Directive(DIRECTIVE_PUSH, caught.value().nodeId())
    var fin = _try_finally(node)
    if fin:
        act.s0 = 2
        act.s1 = 1
        act.s2 = kind
        return Directive(DIRECTIVE_PUSH, fin.value().nodeId())
    return Directive(DIRECTIVE_PASS)


def target_return_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var from_path = x_attr(node, "from", "")
    if from_path.byte_length() > 0:
        var found = ctx.read(from_path)
        if not found:
            raise Error("path: undefined path '" + from_path + "'")
        ctx.set_return_tree(found.value())
        return Directive(DIRECTIVE_RAISE, UNWIND_RETURN)
    var value = Value()
    if x_count(node) > 0:
        value = ctx.eval(x_child(node, 0))
    ctx.set_return(value)
    return Directive(DIRECTIVE_RAISE, UNWIND_RETURN)


def target_seq_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return seq_exec(ctx, act, node)


def target_seq_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    return seq_resume(ctx, act, node)


def target_set_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx
    if x_attr(node, "path", "").byte_length() == 0:
        raise Error("static: SET missing 'path'")


def _inside_loop(ctx: TagCtx) -> Bool:
    for tag in ctx.ancestors:
        if tag == "WHILE" or tag == "FOR" or tag == "FOREACH":
            return True
    return False


def target_loop_control_validate(mut ctx: TagCtx, node: XMLform) raises:
    if not _inside_loop(ctx):
        raise Error("static: <" + x_tag(node) + "> outside a loop")


def target_catch_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx
    var code = x_attr(node, "code", "")
    if code.byte_length() == 0:
        raise Error("static: CATCH needs a code attribute")
    if code != "*" and not is_catchable(code):
        raise Error("static: uncatchable CATCH code '" + code + "'")


def target_set_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var path = x_attr(node, "path", "")
    if path.byte_length() == 0:
        raise Error("mxlang::SET missing 'path'")
    var value = ctx.eval(x_child(node, 0))
    var box = XMLform("v")
    _ = box.setText(value.canonical())
    ctx.write(path, box)
    return Directive(DIRECTIVE_DONE)


def target_fail_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var code = ctx.eval(x_child(node, 0)).canonical()
    var message = ctx.eval(x_child(node, 1)).canonical()
    raise Error(code + ": " + message)


def _ensure_path(ctx: TagCtx, path: String) raises -> XMLform:
    var node = get_path(ctx.data, path)
    if node:
        return node.value()
    set_path(ctx.data, path, "")
    return get_path(ctx.data, path).value()


def target_copy_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var from_path = x_attr(node, "from", "")
    var source = get_path(ctx.data, from_path)
    if not source:
        raise Error("path: undefined path '" + from_path + "'")
    var tree = source.value().clone()
    var rename = x_attr(node, "as", "")
    if rename.byte_length() > 0:
        _ = tree.setTag(rename)
    var target = _ensure_path(ctx, x_attr(node, "to", ""))
    _ = target.appendChild(tree)
    return Directive(DIRECTIVE_DONE)


def target_append_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var value = ctx.eval(x_child(node, 0)).canonical()
    var target = _ensure_path(ctx, x_attr(node, "path", ""))
    var child = target.addElement(x_attr(node, "tag", ""))
    _ = child.setText(value)
    return Directive(DIRECTIVE_DONE)


def target_remove_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var path = x_attr(node, "path", "")
    var target = get_path(ctx.data, path)
    if not target:
        raise Error("path: undefined path '" + path + "'")
    var parent = target.value().parent()
    if not parent:
        raise Error("path: cannot remove root '" + path + "'")
    _ = parent.value().removeChild(target.value())
    return Directive(DIRECTIVE_DONE)


def target_split_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var expr: Optional[XMLform] = Optional[XMLform]()
    for i in range(x_count(node)):
        var c = x_child(node, i)
        if x_tag(c) != "SEP":
            expr = Optional[XMLform](c)
            break
    if not expr:
        raise Error("static: SPLIT needs an expression")
    var text = ctx.eval(expr.value()).canonical()
    var sep = x_attr(node, "sep", "")
    var sep_node = _child_by_tag(node, "SEP")
    if sep_node:
        sep = ctx.eval(x_child(sep_node.value(), 0)).canonical()
    if sep.byte_length() == 0:
        raise Error("type: empty split separator")
    var tag = x_attr(node, "tag", "item")
    if tag.byte_length() == 0:
        tag = String("item")
    var target = _ensure_path(ctx, x_attr(node, "into", ""))
    _ = target.removeChildren()
    for part in text.split(sep):
        var item = target.addElement(tag)
        _ = item.setText(String(part))
    return Directive(DIRECTIVE_DONE)


def target_print_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    ctx.emit(ctx.eval(x_child(node, 0)).canonical())
    return Directive(DIRECTIVE_DONE)


def target_call_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    var name = x_attr(node, "rule", "")
    if name.byte_length() == 0:
        raise Error("static: CALL missing 'rule'")
    var found = -1
    for i in range(len(ctx.symbols)):
        if ctx.symbols[i].name == name:
            found = i
            break
    if found < 0:
        raise Error("static: unknown callable '" + name + "'")
    var unit = ctx.symbols[found].unit
    var entry = ctx.symbols[found].node
    var call_scope = ctx.open_scope()
    ctx.bind_scope(call_scope, CALL_ENTRY_SLOT, Value.from_int(entry))
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) != "ARG":
            continue
        var arg_name = x_attr(child, "name", "")
        if arg_name.byte_length() == 0:
            raise Error("static: CALL ARG missing 'name'")
        ctx.bind_scope(call_scope, arg_name, ctx.eval(x_child(child, 0)))
    act.s0 = 1
    act.s1 = ctx.push_result_swap()
    act.s2 = -1
    var in_path = x_attr(node, "in", "")
    if in_path.byte_length() > 0:
        var found_input = ctx.read(in_path)
        if not found_input:
            raise Error("path: undefined path '" + in_path + "'")
        act.s2 = ctx.push_input_swap()
        ctx.input = found_input.value().clone()
    act.scope = call_scope
    ctx.scope = call_scope
    ctx.call_unit = unit
    return Directive(DIRECTIVE_PUSH, entry)


def target_call_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = node
    if act.s0 == 1:
        act.s0 = 0
        var into = x_attr(node, "into", "")
        if ctx.has_return_tree:
            var tree = ctx.returned_tree()
            if into.byte_length() > 0:
                ctx.write(into, tree)
            else:
                ctx.set_call_tree(tree)
            ctx.has_return_tree = False
        if ctx.has_return:
            var value = ctx.returned_value()
            if into.byte_length() > 0:
                var box = XMLform("v")
                _ = box.setText(value.canonical())
                ctx.write(into, box)
            else:
                ctx.set_call_value(value)
            ctx.has_return = False
    if act.s2 >= 0:
        ctx.input = ctx.blob(act.s2)
        ctx.drop_blob(act.s2)
        act.s2 = -1
    if act.s1 >= 0:
        ctx.out_doc = ctx.blob(act.s1)
        ctx.drop_blob(act.s1)
        act.s1 = -1
    if act.scope > 0:
        ctx.close_scope(act.scope)
        act.scope = 0
    return Directive(DIRECTIVE_DONE)


def target_call_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = node
    if kind == UNWIND_RETURN:
        return Directive(DIRECTIVE_STAY)
    if act.s2 >= 0:
        ctx.input = ctx.blob(act.s2)
        ctx.drop_blob(act.s2)
        act.s2 = -1
    if act.s1 >= 0:
        ctx.out_doc = ctx.blob(act.s1)
        ctx.drop_blob(act.s1)
        act.s1 = -1
    if act.scope > 0:
        ctx.close_scope(act.scope)
        act.scope = 0
    return Directive(DIRECTIVE_PASS)


def target_halt_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_HALT)


struct StdStatements:
    @staticmethod
    def register(mut reg: Registry):
        reg.set_provider("std.statements", "1")
        reg.register_op(
            OpSpec(
                "SEQ",
                "",
                "BODY*",
                exec=target_seq_exec,
                enter=target_seq_resume,
                resume=target_seq_resume,
            )
        )
        reg.register_op(OpSpec("SET", "to", "EXPR", validate=target_set_validate, exec=target_set_exec))
        reg.register_op(OpSpec("HALT", "", "", exec=target_halt_exec))
        reg.register_op(OpSpec("FAIL", "id", "E E", exec=target_fail_exec))
        reg.register_op(
            OpSpec("RETURN", "expr?", "E E", exec=target_return_exec)
        )
        reg.register_op(OpSpec("COPY", "from to as", "", exec=target_copy_exec))
        reg.register_op(OpSpec("APPEND", "path tag", "E", exec=target_append_exec))
        reg.register_op(OpSpec("REMOVE", "path", "", exec=target_remove_exec))
        reg.register_op(OpSpec("SPLIT", "sep into tag", "SEP? E", exec=target_split_exec))
        reg.register_op(OpSpec("PRINT", "", "E", exec=target_print_exec))
        reg.register_op(
            OpSpec(
                "INVOKE_STATIC",
                "name into from",
                "E?",
                validate=target_invoke_static_validate,
                exec=target_invoke_static_exec,
                resume=target_invoke_static_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "CALL",
                "rule in into",
                "",
                exec=target_call_exec,
                resume=target_call_resume,
                unwind=target_call_unwind,
            )
        )
        reg.register_op(
            OpSpec(
                "TRY",
                "",
                "BODY CATCH* FINALLY?",
                exec=target_try_exec,
                enter=target_try_enter,
                resume=target_try_resume,
                unwind=target_try_unwind,
            )
        )
        reg.register_op(
            OpSpec(
                "CATCH",
                "code subcode",
                "BODY*",
                validate=target_catch_validate,
                exec=target_seq_exec,
                enter=target_seq_resume,
                resume=target_seq_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "FINALLY",
                "",
                "BODY*",
                exec=target_seq_exec,
                enter=target_seq_resume,
                resume=target_seq_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "IF",
                "",
                "E THEN ELSE?",
                exec=target_if_exec,
                resume=target_if_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "THEN",
                "",
                "BODY*",
                exec=target_seq_exec,
                enter=target_seq_resume,
                resume=target_seq_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "ELSE",
                "",
                "BODY*",
                exec=target_seq_exec,
                enter=target_seq_resume,
                resume=target_seq_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "WHILE",
                "",
                "E BODY",
                exec=target_while_exec,
                enter=target_while_enter,
                resume=target_while_resume,
                unwind=target_while_unwind,
            )
        )
        reg.register_op(
            OpSpec("BREAK", "", "", validate=target_loop_control_validate, exec=target_break_exec)
        )
        reg.register_op(
            OpSpec(
                "CONTINUE",
                "",
                "",
                validate=target_loop_control_validate,
                exec=target_continue_exec,
            )
        )
        reg.register_op(
            OpSpec(
                "FOR",
                "var",
                "FROM TO BODY",
                exec=target_for_exec,
                enter=target_for_enter,
                resume=target_for_resume,
                unwind=target_for_unwind,
            )
        )
        reg.register_op(
            OpSpec(
                "FOREACH",
                "var path",
                "BODY",
                exec=target_foreach_exec,
                enter=target_for_enter,
                resume=target_foreach_resume,
                unwind=target_for_unwind,
            )
        )
        reg.register_op(
            OpSpec(
                "BODY",
                "",
                "BODY*",
                exec=target_seq_exec,
                enter=target_seq_resume,
                resume=target_seq_resume,
            )
        )




# ---- fault codes -----------------------------------------------------------

