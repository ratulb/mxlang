# `mxlang::target` expression handlers: NUM/TEXT/EQ/NE/comparisons/arithmetic/
# logic/CONCAT + path reads (GET/EXISTS/COUNT). Pure `TagCtx` tag methods; no
# kernel control flow, no `MachineCtx`.
from mxtree import XMLform

from .common import (
    E_ADD,
    E_AND,
    E_DIV,
    E_GE,
    E_GT,
    E_LE,
    E_LT,
    E_MOD,
    E_MUL,
    E_NE,
    E_OR,
    E_SUB,
    KIND_BOOL,
    KIND_FLOAT,
    KIND_INT,
    x_attr,
    x_child,
    x_tag,
    x_text,
)
from .numbers import (
    Value,
    checked_add,
    checked_div,
    checked_float_add,
    checked_float_mul,
    checked_float_sub,
    checked_mod,
    checked_mul,
    checked_sub,
    compare_numbers_ordered,
    number_as_float,
    number_from_value,
    parse_int,
    parse_number,
)
from .paths import path_attr
from .tag_ctx import TagCtx


def _literal_value(node: XMLform) raises -> Value:
    var tag = x_tag(node)
    if tag == "TEXT":
        return Value.from_text(x_text(node))
    if tag == "NUM":
        var n = parse_number(x_text(node))
        if n.kind == KIND_INT:
            return Value.from_int(n.int_value)
        return Value.from_float(n.float_value)
    raise Error("mxlang::target unsupported literal <" + tag + ">")


def target_num_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    return _literal_value(node)


def target_text_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    return Value.from_text(x_text(node))


def target_eq_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = ctx.eval(x_child(node, 0))
    var b = ctx.eval(x_child(node, 1))
    return Value.from_bool(_value_equal(a, b))


def target_get_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var path = x_attr(node, "path", "")
    var attr = path_attr(path)
    var found = ctx.read(path)
    if found:
        if attr.byte_length() > 0:
            if found.value().hasAttribute(attr):
                return Value.from_text(found.value().getAttribute(attr, ""))
            raise Error("path: undefined path '" + path + "'")
        return Value.from_text(x_text(found.value()))
    if node.hasAttribute("default"):
        return Value.from_text(x_attr(node, "default", ""))
    raise Error("path: undefined path '" + path + "'")


def target_exists_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var path = x_attr(node, "path", "")
    var attr = path_attr(path)
    var found = ctx.read(path)
    if not found:
        return Value.from_bool(False)
    if attr.byte_length() > 0:
        return Value.from_bool(found.value().hasAttribute(attr))
    return Value.from_bool(True)


def target_count_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var path = x_attr(node, "path", "")
    var found = ctx.read(path)
    if not found:
        if node.hasAttribute("default"):
            return Value.from_int(parse_int(x_attr(node, "default", "")))
        raise Error("path: undefined path '" + path + "'")
    return Value.from_int(len(found.value()))




def _value_equal(a: Value, b: Value) raises -> Bool:
    if (
        a.kind == KIND_INT
        or a.kind == KIND_FLOAT
        or b.kind == KIND_INT
        or b.kind == KIND_FLOAT
    ):
        return compare_numbers_ordered(number_from_value(a), number_from_value(b)) == 0
    if a.kind == KIND_BOOL and b.kind == KIND_BOOL:
        return a.flag == b.flag
    return a.canonical() == b.canonical()


def target_ne_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = ctx.eval(x_child(node, 0))
    var b = ctx.eval(x_child(node, 1))
    return Value.from_bool(not _value_equal(a, b))


def _float_arith[op: Int](a: Float64, b: Float64) raises -> Value:
    if op == E_ADD:
        return Value.from_float(checked_float_add(a, b))
    if op == E_SUB:
        return Value.from_float(checked_float_sub(a, b))
    return Value.from_float(checked_float_mul(a, b))


def _int_arith[op: Int](a: Int, b: Int) raises -> Value:
    if op == E_ADD:
        return Value.from_int(checked_add(a, b))
    if op == E_SUB:
        return Value.from_int(checked_sub(a, b))
    return Value.from_int(checked_mul(a, b))


def _arith[op: Int](mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = number_from_value(ctx.eval(x_child(node, 0)))
    var b = number_from_value(ctx.eval(x_child(node, 1)))
    if a.kind == KIND_FLOAT or b.kind == KIND_FLOAT:
        return _float_arith[op](number_as_float(a), number_as_float(b))
    return _int_arith[op](a.int_value, b.int_value)


def target_add_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _arith[E_ADD](ctx, node)


def target_sub_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _arith[E_SUB](ctx, node)


def target_mul_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _arith[E_MUL](ctx, node)


def target_div_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_int(checked_div(ctx.eval_int(x_child(node, 0)), ctx.eval_int(x_child(node, 1))))


def target_mod_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_int(checked_mod(ctx.eval_int(x_child(node, 0)), ctx.eval_int(x_child(node, 1))))


def _compare[op: Int](mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = number_from_value(ctx.eval(x_child(node, 0)))
    var b = number_from_value(ctx.eval(x_child(node, 1)))
    var order = compare_numbers_ordered(a, b)
    if op == E_GT:
        return Value.from_bool(order > 0)
    if op == E_LT:
        return Value.from_bool(order < 0)
    if op == E_GE:
        return Value.from_bool(order >= 0)
    return Value.from_bool(order <= 0)


def target_gt_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _compare[E_GT](ctx, node)


def target_lt_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _compare[E_LT](ctx, node)


def target_ge_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _compare[E_GE](ctx, node)


def target_le_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _compare[E_LE](ctx, node)


def target_and_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = ctx.eval_bool(x_child(node, 0))
    if not a:
        return Value.from_bool(False)
    return Value.from_bool(ctx.eval_bool(x_child(node, 1)))


def target_or_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = ctx.eval_bool(x_child(node, 0))
    if a:
        return Value.from_bool(True)
    return Value.from_bool(ctx.eval_bool(x_child(node, 1)))


def target_not_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_bool(not ctx.eval_bool(x_child(node, 0)))


def target_concat_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var out = String("")
    for child in node.children():
        out += ctx.eval(child).canonical()
    return Value.from_text(out)
