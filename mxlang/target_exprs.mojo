# `mxlang::target` expression handlers: NUM/TEXT/EQ/NE/comparisons/arithmetic/
# logic/CONCAT + path reads (GET/EXISTS/COUNT). Pure `TagCtx` tag methods; no
# kernel control flow, no `MachineCtx`.
from mxtree import XMLform

from .common import (
    E_ADD,
    E_AND,
    E_CEIL,
    E_CONTAINS,
    E_DIV,
    E_ENDS_WITH,
    E_FLOOR,
    E_INDEX_OF,
    E_JOIN,
    E_LEN,
    E_LOWER,
    E_QUOT,
    E_REPLACE,
    E_ROUND,
    E_STARTS_WITH,
    E_SUBSTR,
    E_TO_FLOAT,
    E_TRIM,
    E_TRUNC,
    E_UPPER,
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
    checked_float_quot,
    checked_float_sub,
    float_to_int,
    checked_mod,
    checked_mul,
    checked_sub,
    compare_numbers_ordered,
    number_as_float,
    number_from_value,
    numbers_equal,
    parse_int,
    parse_number,
)
from .op_spec import OpSpec
from .paths import path_attr
from .registry import Registry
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


def target_num_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx
    try:
        _ = _literal_value(node)
    except e:
        raise Error("static: invalid NUM: " + String(e))


def target_num_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    return _literal_value(node)


def target_char_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    var code = parse_int(x_attr(node, "code", ""))
    if (
        code < 1
        or code > 0x10FFFF
        or (code >= 0xD800 and code <= 0xDFFF)
        or code == 0xFFFE
        or code == 0xFFFF
    ):
        raise Error("type: invalid CHAR code")
    return Value.from_text(chr(code))


def target_text_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    return Value.from_text(x_text(node))


def target_eq_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = ctx.eval(x_child(node, 0))
    var b = ctx.eval(x_child(node, 1))
    return Value.from_bool(_value_equal(a, b))


def target_get_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx
    if x_attr(node, "path", "").byte_length() == 0:
        raise Error("static: GET missing 'path'")


def target_get_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var path = x_attr(node, "path", "")
    var attr = path_attr(path)
    if attr.byte_length() == 0:
        var scoped = ctx.lookup_scope(path)
        if scoped:
            return scoped.value().copy()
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
        return numbers_equal(number_from_value(a), number_from_value(b))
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


def _eval_string(mut ctx: TagCtx, node: XMLform, index: Int) raises -> String:
    return ctx.eval(x_child(node, index)).canonical()


def _codepoints(s: String) raises -> List[String]:
    var out = List[String]()
    for cp in s.codepoint_slices():
        out.append(String(cp))
    return out^


def _starts_with(s: String, prefix: String) -> Bool:
    var hit: Optional[Int] = s.find(prefix)
    if not hit:
        return False
    return hit.value() == 0


def _ends_with(s: String, suffix: String) -> Bool:
    if suffix.byte_length() > s.byte_length():
        return False
    var at = s.byte_length() - suffix.byte_length()
    var hit: Optional[Int] = s.find(suffix, at)
    if not hit:
        return False
    return hit.value() == at


def target_len_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_int(len(_codepoints(_eval_string(ctx, node, 0))))


def target_upper_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_text(_eval_string(ctx, node, 0).upper())


def target_lower_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_text(_eval_string(ctx, node, 0).lower())


def target_trim_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_text(String(_eval_string(ctx, node, 0).strip()))


def target_contains_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var hay = _eval_string(ctx, node, 0)
    var needle = _eval_string(ctx, node, 1)
    var hit: Optional[Int] = hay.find(needle)
    if hit:
        return Value.from_bool(True)
    return Value.from_bool(False)


def target_starts_with_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_bool(
        _starts_with(_eval_string(ctx, node, 0), _eval_string(ctx, node, 1))
    )


def target_ends_with_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_bool(
        _ends_with(_eval_string(ctx, node, 0), _eval_string(ctx, node, 1))
    )


def target_replace_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var text = _eval_string(ctx, node, 0)
    var old = _eval_string(ctx, node, 1)
    var new = _eval_string(ctx, node, 2)
    return Value.from_text(text.replace(old, new))


def target_index_of_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var hay = _eval_string(ctx, node, 0)
    var needle = _eval_string(ctx, node, 1)
    var hit: Optional[Int] = hay.find(needle)
    if not hit:
        return Value.from_int(0)
    var byte_at = hit.value()
    var seen = 0
    var index = 1
    for cp in hay.codepoint_slices():
        if seen == byte_at:
            return Value.from_int(index)
        seen += cp.byte_length()
        index += 1
    return Value.from_int(0)


def target_substr_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var cps = _codepoints(_eval_string(ctx, node, 0))
    var start = ctx.eval_int(x_child(node, 1))
    var length = ctx.eval_int(x_child(node, 2))
    if start < 1 or length < 0:
        raise Error("arith: bad substring range")
    if start - 1 >= len(cps) or length == 0:
        return Value.from_text(String(""))
    var last = start - 1 + length
    if last > len(cps):
        last = len(cps)
    var out = String("")
    for i in range(start - 1, last):
        out += cps[i]
    return Value.from_text(out)


def target_join_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var path = x_attr(node, "path", "")
    var found = ctx.read(path)
    if not found:
        raise Error("path: undefined path '" + path + "'")
    var sep = x_attr(node, "sep", "")
    var joined = String("")
    var first = True
    for child in found.value().children():
        if not first:
            joined += sep
        joined += x_text(child)
        first = False
    return Value.from_text(joined)


def target_quot_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var a = number_as_float(number_from_value(ctx.eval(x_child(node, 0))))
    var b = number_as_float(number_from_value(ctx.eval(x_child(node, 1))))
    return Value.from_float(checked_float_quot(a, b))


def _rounding[op: Int](v: Value) raises -> Value:
    var num = number_from_value(v)
    if num.kind == KIND_INT:
        return Value.from_int(num.int_value)
    return Value.from_int(float_to_int(num.float_value, op))


def target_to_float_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return Value.from_float(ctx.eval(x_child(node, 0)).as_float())


def target_floor_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _rounding[E_FLOOR](ctx.eval(x_child(node, 0)))


def target_ceil_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _rounding[E_CEIL](ctx.eval(x_child(node, 0)))


def target_round_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _rounding[E_ROUND](ctx.eval(x_child(node, 0)))


def target_trunc_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    return _rounding[E_TRUNC](ctx.eval(x_child(node, 0)))


struct StdExpressions:
    @staticmethod
    def register(mut reg: Registry):
        reg.set_provider("std.expressions", "1")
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
