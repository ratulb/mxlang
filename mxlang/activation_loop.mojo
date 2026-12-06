# `mxlang::Machine`: v1 target activation loop (scaffolding).
#
# This is the first slice of the VISION §2.1 target kernel, placed beside the
# legacy `mxlang::Machine`. It runs a `Unit` through the tag direction:
#
#   exec(ctx, act, node)     -> Directive   statement entry (leaf or STAY)
#   enter(ctx, act, node)    -> Directive   activation start (after STAY)
#   resume(ctx, act, node)   -> Directive   child/effect continuation
#   unwind(ctx, act, node, kind) -> Directive  non-local exit (PASS falls through)
#
# v1 rule (documented, not yet final):
#   * every reached node starts with `exec`;
#   * `exec -> STAY` means "open an activation"; the kernel pushes it, then calls
#     `enter` to start it (spike D's `enter` model);
#   * `exec -> DONE/HALT/RAISE` is an inline leaf: no activation is pushed;
#   * `PUSH(child)` runs the child via `exec`; a leaf that completes inline is not
#     kept on the stack (VISION §2.1.3 leaf rule);
#   * `STAY` from `enter`/`resume` asks the kernel to resume that activation;
#   * `unwind` is the only non-local exit; `PASS` pops and keeps unwinding.
#
# Not wired yet: slim `Effect`/YIELD parking, scopes, `Program.units`, general
# expression eval through `TagCtx`. This slice proves SEQ/SET/HALT and unwind.

from mxtree import XMLform

from .activation import Activation
from .bind import bind
from .callable import CALL_ENTRY_SLOT
from .common import (
    KIND_BOOL,
    KIND_FLOAT,
    KIND_INT,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
    x_attr,
    x_child,
    x_count,
    x_tag,
    x_text,
)
from .directive import (
    DIRECTIVE_DONE,
    DIRECTIVE_HALT,
    DIRECTIVE_PASS,
    DIRECTIVE_PUSH,
    DIRECTIVE_RAISE,
    DIRECTIVE_STAY,
    DIRECTIVE_YIELD,
    Directive,
)
from .effect import Effect
from .effect_result import EffectResult
from .fault import Fault
from .link_unit import link_unit
from .numbers import (
    Value,
    number_from_value,
    numbers_equal,
    parse_int,
    parse_number,
)
from .op_spec import OpSpec
from .paths import get_path, path_attr, replace_path_contents, set_path
from .registry import FrozenRegistry, Registry
from .seq import seq_exec, seq_resume
from .tag_ctx import EvalChildFn, TagCtx
from .target_invoke import (
    target_invoke_static_exec,
    target_invoke_static_resume,
    target_invoke_static_validate,
)
from .target_exprs import (
    target_add_eval,
    target_ceil_eval,
    target_contains_eval,
    target_ends_with_eval,
    target_floor_eval,
    target_index_of_eval,
    target_join_eval,
    target_len_eval,
    target_lower_eval,
    target_quot_eval,
    target_replace_eval,
    target_round_eval,
    target_starts_with_eval,
    target_substr_eval,
    target_to_float_eval,
    target_trim_eval,
    target_trunc_eval,
    target_upper_eval,
    target_and_eval,
    target_char_eval,
    target_concat_eval,
    target_count_eval,
    target_div_eval,
    target_eq_eval,
    target_exists_eval,
    target_ge_eval,
    target_get_eval,
    target_get_validate,
    target_gt_eval,
    target_le_eval,
    target_lt_eval,
    target_mod_eval,
    target_mul_eval,
    target_ne_eval,
    target_not_eval,
    target_num_eval,
    target_num_validate,
    target_or_eval,
    target_sub_eval,
    target_text_eval,
)
from .program import Program
from .unit import Symbol, Unit
from .unwind import UNWIND_BREAK, UNWIND_CONTINUE, UNWIND_FAULT, UNWIND_RETURN


# ---- kernel-provided TagCtx callbacks (no hidden state) --------------------

def target_read_path(mut ctx: TagCtx, path: String) raises -> Optional[XMLform]:
    if path == "$in":
        return Optional[XMLform](ctx.input.copy())
    if path == "$msg":
        return Optional[XMLform](ctx.message.copy())
    if path.startswith("$in/"):
        return get_path(ctx.input, String(path[byte=4:path.byte_length()]))
    if path.startswith("$msg/"):
        return get_path(ctx.message, String(path[byte=5:path.byte_length()]))
    return get_path(ctx.data, path)


def target_write_path(mut ctx: TagCtx, path: String, tree: XMLform) raises:
    if path == "$in" or path.startswith("$in/") or path == "$msg" or path.startswith("$msg/"):
        raise Error("static: root is read-only")
    if x_count(tree) == 0 and len(tree.attributeNames()) == 0:
        var box = XMLform("v")
        _ = box.setText(x_text(tree))
        replace_path_contents(ctx.data, path, box)
    else:
        replace_path_contents(ctx.data, path, tree)


# ---- standard target ops for this slice ------------------------------------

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
    act.s2 = -1
    var in_path = x_attr(node, "in", "")
    if in_path.byte_length() > 0:
        var found_input = ctx.read(in_path)
        if not found_input:
            raise Error("path: undefined path '" + in_path + "'")
        var saved_input = ctx.input.copy()
        act.s2 = ctx.push_blob(saved_input)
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


def target_authoring_registry() raises -> Registry:
    var reg = Registry()
    _ = reg.register_effect("invoke")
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
    reg.register_op(OpSpec("NUM", "", "", validate=target_num_validate, eval=target_num_eval))
    reg.register_op(OpSpec("TEXT", "", "", eval=target_text_eval))
    reg.register_op(OpSpec("CHAR", "code", "", eval=target_char_eval))
    reg.register_op(OpSpec("EQ", "", "E E", eval=target_eq_eval))
    reg.register_op(OpSpec("GET", "path default", "", validate=target_get_validate, eval=target_get_eval))
    reg.register_op(OpSpec("EXISTS", "path", "", eval=target_exists_eval))
    reg.register_op(OpSpec("COUNT", "path default", "", eval=target_count_eval))
    reg.register_op(OpSpec("ADD", "", "E E", eval=target_add_eval))
    reg.register_op(OpSpec("SUB", "", "E E", eval=target_sub_eval))
    reg.register_op(OpSpec("MUL", "", "E E", eval=target_mul_eval))
    reg.register_op(OpSpec("DIV", "", "E E", eval=target_div_eval))
    reg.register_op(OpSpec("MOD", "", "E E", eval=target_mod_eval))
    reg.register_op(OpSpec("GT", "", "E E", eval=target_gt_eval))
    reg.register_op(OpSpec("LT", "", "E E", eval=target_lt_eval))
    reg.register_op(OpSpec("GE", "", "E E", eval=target_ge_eval))
    reg.register_op(OpSpec("LE", "", "E E", eval=target_le_eval))
    reg.register_op(OpSpec("NE", "", "E E", eval=target_ne_eval))
    reg.register_op(OpSpec("AND", "", "E E", eval=target_and_eval))
    reg.register_op(OpSpec("OR", "", "E E", eval=target_or_eval))
    reg.register_op(OpSpec("NOT", "", "E", eval=target_not_eval))
    reg.register_op(OpSpec("CONCAT", "", "E*", eval=target_concat_eval))
    reg.register_op(OpSpec("LEN", "", "E", eval=target_len_eval))
    reg.register_op(OpSpec("SUBSTR", "", "E E E", eval=target_substr_eval))
    reg.register_op(OpSpec("CONTAINS", "", "E E", eval=target_contains_eval))
    reg.register_op(OpSpec("STARTS_WITH", "", "E E", eval=target_starts_with_eval))
    reg.register_op(OpSpec("ENDS_WITH", "", "E E", eval=target_ends_with_eval))
    reg.register_op(OpSpec("UPPER", "", "E", eval=target_upper_eval))
    reg.register_op(OpSpec("LOWER", "", "E", eval=target_lower_eval))
    reg.register_op(OpSpec("TRIM", "", "E", eval=target_trim_eval))
    reg.register_op(OpSpec("REPLACE", "", "E E E", eval=target_replace_eval))
    reg.register_op(OpSpec("INDEX_OF", "", "E E", eval=target_index_of_eval))
    reg.register_op(OpSpec("JOIN", "path sep", "", eval=target_join_eval))
    reg.register_op(OpSpec("QUOT", "", "E E", eval=target_quot_eval))
    reg.register_op(OpSpec("TO_FLOAT", "", "E", eval=target_to_float_eval))
    reg.register_op(OpSpec("FLOOR", "", "E", eval=target_floor_eval))
    reg.register_op(OpSpec("CEIL", "", "E", eval=target_ceil_eval))
    reg.register_op(OpSpec("ROUND", "", "E", eval=target_round_eval))
    reg.register_op(OpSpec("TRUNC", "", "E", eval=target_trunc_eval))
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
    reg.register_op(OpSpec("BREAK", "", "", exec=target_break_exec))
    reg.register_op(OpSpec("CONTINUE", "", "", exec=target_continue_exec))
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
    return reg^


# ---- fault codes -----------------------------------------------------------

def split_fault_code(message: String) -> Tuple[String, String]:
    var b = message.as_bytes()
    var i = 0
    while i < len(b):
        var c = b[i]
        if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95:
            i += 1
        else:
            break
    if i == 0 or i + 1 >= len(b) or b[i] != 58 or b[i + 1] != 32:
        return (String("fault"), message.copy())
    return (String(message[byte=0:i]), String(message[byte=i + 2 :]))


# ---- kernel ----------------------------------------------------------------

struct Machine(Movable):
    var units: List[Unit]
    var symbols: List[Symbol]
    var frozen: FrozenRegistry
    var ctx: TagCtx
    var stack: List[Activation]
    var entry_unit: Int
    var root: Int
    var directive_unit: Int
    var status: Int
    var steps: Int
    var max_steps: Int
    var pending: Directive
    var pending_effect: Optional[Effect]
    var fault: Fault
    var started: Bool

    def __init__(
        out self,
        var tree: XMLform,
        var data: XMLform,
        frozen: FrozenRegistry,
        max_steps: Int = 100000,
    ) raises:
        var sources = List[XMLform]()
        sources.append(tree^)
        var program = Program(sources^, frozen)
        self.units = program.units.copy()
        self.symbols = List[Symbol]()
        for i in range(len(program.symbols)):
            self.symbols.append(program.symbols[i].symbol())
        self.frozen = program.frozen.copy()
        self.entry_unit = program.entry_unit
        self.root = program.entry_node
        self.directive_unit = self.entry_unit
        self.ctx = TagCtx(
            data^,
            read_path=target_read_path,
            write_path=target_write_path,
            steps=0,
            fuel=max_steps,
        )
        var eval_ops = List[EvalChildFn]()
        for i in range(len(self.frozen.op_table)):
            eval_ops.append(self.frozen.op_table[i].eval)
        self.ctx.set_eval(self.units[self.entry_unit].copy(), eval_ops^)
        self.ctx.set_symbols(self.symbols.copy())
        self.ctx.set_natives(self.frozen.native_table.copy(), self.frozen.allowed_caps)
        self.ctx.set_effects(self.frozen.effect_table.copy())
        self.stack = List[Activation]()
        self.status = STATUS_RUNNING
        self.steps = 0
        self.max_steps = max_steps
        self.pending = Directive(DIRECTIVE_DONE)
        self.pending_effect = Optional[Effect]()
        self.fault = Fault()
        self.started = False

    def __init__(
        out self,
        var program: Program,
        var data: XMLform,
        max_steps: Int = 100000,
    ) raises:
        self.units = program.units.copy()
        self.symbols = List[Symbol]()
        for i in range(len(program.symbols)):
            self.symbols.append(program.symbols[i].symbol())
        self.frozen = program.frozen.copy()
        self.entry_unit = program.entry_unit
        self.root = program.entry_node
        self.directive_unit = self.entry_unit
        self.ctx = TagCtx(
            data^,
            read_path=target_read_path,
            write_path=target_write_path,
            steps=0,
            fuel=max_steps,
        )
        var eval_ops = List[EvalChildFn]()
        for i in range(len(self.frozen.op_table)):
            eval_ops.append(self.frozen.op_table[i].eval)
        self.ctx.set_eval(self.units[self.entry_unit].copy(), eval_ops^)
        self.ctx.set_symbols(self.symbols.copy())
        self.ctx.set_natives(self.frozen.native_table.copy(), self.frozen.allowed_caps)
        self.ctx.set_effects(self.frozen.effect_table.copy())
        self.stack = List[Activation]()
        self.status = STATUS_RUNNING
        self.steps = 0
        self.max_steps = max_steps
        self.pending = Directive(DIRECTIVE_DONE)
        self.pending_effect = Optional[Effect]()
        self.fault = Fault()
        self.started = False

    def data(self) raises -> XMLform:
        return self.ctx.data.copy()

    def fault_code(self) -> String:
        return self.fault.code.copy()

    def output_text(self) -> String:
        return self.ctx.output_text()

    def has_result(self) -> Bool:
        return self.ctx.has_return or self.ctx.has_return_tree

    def has_result_tree(self) -> Bool:
        return self.ctx.has_return_tree

    def result(self) raises -> Value:
        return self.ctx.returned_value()

    def result_tree(self) raises -> XMLform:
        return self.ctx.returned_tree()

    def call_result(self) raises -> Value:
        return self.ctx.call_result()

    def call_result_tree(self) raises -> XMLform:
        return self.ctx.call_tree_value()

    def _op_at(self, unit_idx: Int, node_id: Int) raises -> Int:
        var unit = self.units[unit_idx].copy()
        if node_id < 0 or node_id >= len(unit.binding):
            raise Error("state: bad node id " + String(node_id))
        var op = unit.binding[node_id]
        if op < 0:
            raise Error(
                "static: unknown tag <"
                + x_tag(unit.tree.nodeById(node_id))
                + ">"
            )
        if op >= len(self.frozen.op_table):
            raise Error("state: bad op id " + String(op))
        return op

    def _spec_at(self, unit_idx: Int, node_id: Int) raises -> OpSpec:
        var op = self._op_at(unit_idx, node_id)
        return self.frozen.op_table[op].copy()

    def _start(mut self, unit_idx: Int, node_id: Int) raises -> Directive:
        var op = self._op_at(unit_idx, node_id)
        var unit = self.units[unit_idx].copy()
        var act = Activation(op, node_id, scope=self.ctx.scope, unit=unit_idx)
        var node = unit.tree.nodeById(node_id)
        var spec = self.frozen.op_table[op].copy()
        self.directive_unit = unit_idx
        self.ctx.set_unit(unit^)
        var d = spec.exec(self.ctx, act, node)
        if d.code == DIRECTIVE_STAY:
            d = spec.enter(self.ctx, act, node)
            if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY or d.code == DIRECTIVE_YIELD:
                self.stack.append(act^)
            return d^
        if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_YIELD:
            self.stack.append(act^)
        return d^

    def _resume_top(mut self) raises -> Directive:
        var top = len(self.stack) - 1
        var act = self.stack[top].copy()
        var unit = self.units[act.unit].copy()
        var node = unit.tree.nodeById(act.node)
        var spec = self._spec_at(act.unit, act.node)
        self.directive_unit = act.unit
        self.ctx.set_unit(unit^)
        self.ctx.scope = act.scope
        var d = spec.resume(self.ctx, act, node)
        if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY or d.code == DIRECTIVE_YIELD:
            self.stack[top] = act^
        return d^

    def _unwind_top(mut self, kind: Int) raises -> Directive:
        var top = len(self.stack) - 1
        var act = self.stack[top].copy()
        var unit = self.units[act.unit].copy()
        var node = unit.tree.nodeById(act.node)
        var spec = self._spec_at(act.unit, act.node)
        self.directive_unit = act.unit
        self.ctx.set_unit(unit^)
        self.ctx.scope = act.scope
        var d = spec.unwind(self.ctx, act, node, kind)
        if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY:
            self.stack[top] = act^
        return d^

    def _unwind(mut self, kind: Int) raises -> Directive:
        while len(self.stack) > 0:
            var d = self._unwind_top(kind)
            if d.code == DIRECTIVE_PUSH or d.code == DIRECTIVE_STAY:
                return d^
            if d.code == DIRECTIVE_DONE:
                _ = self.stack.pop()
                if len(self.stack) == 0:
                    self.status = STATUS_DONE
                    return Directive(DIRECTIVE_DONE)
                return self._resume_top()
            _ = self.stack.pop()
        if kind == UNWIND_RETURN:
            self.status = STATUS_DONE
            return Directive(DIRECTIVE_DONE)
        if kind != UNWIND_FAULT or self.fault.code.byte_length() == 0:
            self.fault.code = "unwind"
            self.fault.message = "uncaught unwind kind " + String(kind)
            self.fault.step = self.steps
        self.status = STATUS_FAULTED
        return Directive(DIRECTIVE_DONE)

    def _set_error(mut self, message: String):
        var parts = split_fault_code(message)
        self.fault.code = parts[0]
        self.fault.message = parts[1]
        self.fault.step = self.steps
        self.ctx.fault_code = parts[0]
        self.ctx.fault_subcode = String("")

    def _fail_error(mut self, message: String):
        var parts = split_fault_code(message)
        self._fail(parts[0], parts[1])

    def _fail(mut self, code: String, message: String):
        self.fault.code = code.copy()
        self.fault.message = message.copy()
        self.fault.step = self.steps
        self.status = STATUS_FAULTED

    def _budget(mut self):
        self.fault.code = "budget"
        self.fault.message = "fuel exhausted"
        self.fault.step = self.steps
        self.status = STATUS_SUSPENDED

    def run(mut self) raises:
        if self.status != STATUS_RUNNING:
            return
        var d: Directive
        if not self.started:
            self.started = True
            try:
                d = self._start(self.entry_unit, self.root)
            except e:
                self._set_error(String(e))
                d = self._unwind(UNWIND_FAULT)
                if self.status != STATUS_RUNNING:
                    return
            if d.code == DIRECTIVE_DONE and len(self.stack) == 0:
                self.status = STATUS_DONE
                return
        else:
            d = self.pending.copy()
        while True:
            self.steps += 1
            if self.steps > self.max_steps:
                self._budget()
                return
            self.ctx.steps = self.steps
            self.ctx.fuel = self.max_steps - self.steps
            try:
                if d.code == DIRECTIVE_DONE:
                    if len(self.stack) == 0:
                        self.status = STATUS_DONE
                        return
                    _ = self.stack.pop()
                    if len(self.stack) == 0:
                        self.status = STATUS_DONE
                        return
                    d = self._resume_top()
                elif d.code == DIRECTIVE_PUSH:
                    var push_unit = self.directive_unit
                    if self.ctx.call_unit >= 0:
                        push_unit = self.ctx.take_call_unit()
                    var child = self._start(push_unit, d.arg)
                    if child.code == DIRECTIVE_DONE:
                        if len(self.stack) == 0:
                            self.status = STATUS_DONE
                            return
                        d = self._resume_top()
                    else:
                        d = child^
                elif d.code == DIRECTIVE_STAY:
                    d = self._resume_top()
                elif d.code == DIRECTIVE_HALT:
                    self.status = STATUS_DONE
                    return
                elif d.code == DIRECTIVE_RAISE:
                    d = self._unwind(d.arg)
                    if self.status != STATUS_RUNNING:
                        return
                elif d.code == DIRECTIVE_YIELD:
                    try:
                        self.pending_effect = Optional[Effect](self.ctx.take_effect())
                    except e:
                        self._fail("state", String(e))
                        return
                    self.pending = Directive(DIRECTIVE_STAY)
                    self.status = STATUS_EFFECT
                    return
                elif d.code == DIRECTIVE_PASS:
                    self._fail("state", "PASS outside unwind")
                    return
                else:
                    self._fail("state", "bad directive code " + String(d.code))
                    return
            except e:
                self._set_error(String(e))
                d = self._unwind(UNWIND_FAULT)
                if self.status != STATUS_RUNNING:
                    return
                continue

    def resume_fault(mut self, code: String, message: String) raises:
        if self.status != STATUS_EFFECT:
            raise Error("state: resume_fault without a pending effect")
        self.pending_effect = Optional[Effect]()
        self.status = STATUS_RUNNING
        self._set_error(code + ": " + message)
        self.pending = self._unwind(UNWIND_FAULT)
        self.run()

    def resume_effect(mut self, result: EffectResult) raises:
        if self.status != STATUS_EFFECT:
            raise Error("state: resume_effect without a pending effect")
        self.ctx.set_result(result)
        self.pending_effect = Optional[Effect]()
        self.status = STATUS_RUNNING
        self.pending = Directive(DIRECTIVE_STAY)
        self.run()


def target_registry() raises -> FrozenRegistry:
    var reg = target_authoring_registry()
    return reg.freeze()
