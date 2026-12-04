from mxtree import XMLform
from .common import (
    E_ADD,
    E_AND,
    E_CEIL,
    E_CONTAINS,
    E_DIV,
    E_ENDS_WITH,
    E_FLOOR,
    E_GE,
    E_GT,
    E_INDEX_OF,
    E_JOIN,
    E_LE,
    E_LEN,
    E_LOWER,
    E_LT,
    E_MOD,
    E_MUL,
    E_NE,
    E_REPLACE,
    E_ROUND,
    E_STARTS_WITH,
    E_SUB,
    E_SUBSTR,
    E_TRIM,
    E_UPPER,
    E_TO_FLOAT,
    E_TRUNC,
    KIND_BOOL,
    KIND_FLOAT,
    KIND_INT,
    as_optional,
    fail,
    x_attr,
    x_child,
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
    checked_mod,
    checked_mul,
    checked_sub,
    compare_numbers_ordered,
    float_to_int,
    number_as_float,
    number_from_value,
    numbers_equal,
    parse_int,
    parse_number,
)
from .paths import get_path, path_attr
from .registry import MachineCtx


def e_num(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    _ = ctx
    var n = parse_number(x_text(node))
    if n.kind == KIND_INT:
        return Value.from_int(n.int_value)
    return Value.from_float(n.float_value)


def e_text(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    _ = ctx
    return Value.from_text(x_text(node))


def e_char(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var code = parse_int(x_attr(node, "code", ""))
    if (
        code < 1
        or code > 0x10FFFF
        or (code >= 0xD800 and code <= 0xDFFF)
        or code == 0xFFFE
        or code == 0xFFFF
    ):
        fail("type", "invalid CHAR code", as_optional(node), ctx.steps)
    return Value.from_text(chr(code))


def e_get(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var path = x_attr(node, "path", "")
    var attr = path_attr(path)
    var found = ctx.read(path)
    if found:
        if attr.byte_length() > 0:
            if found.value().hasAttribute(attr):
                return Value.from_text(found.value().getAttribute(attr, ""))
            fail("path", "undefined path '" + path + "'", as_optional(node), ctx.steps)
        return Value.from_text(x_text(found.value()))
    if node.hasAttribute("default"):
        return Value.from_text(x_attr(node, "default", ""))
    fail("path", "undefined path '" + path + "'", as_optional(node), ctx.steps)
    return Value()


def e_exists(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var path = x_attr(node, "path", "")
    var attr = path_attr(path)
    var found = ctx.read(path)
    if not found:
        return Value.from_bool(False)
    if attr.byte_length() > 0:
        return Value.from_bool(found.value().hasAttribute(attr))
    return Value.from_bool(True)


def e_count(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var found = ctx.read(x_attr(node, "path", ""))
    if not found:
        if node.hasAttribute("default"):
            return Value.from_int(parse_int(x_attr(node, "default", "")))
        fail("path", "undefined path '" + x_attr(node, "path", "") + "'", as_optional(node), ctx.steps)
    return Value.from_int(len(found.value()))


def int_arith[op: Int](mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var a = ctx.eval_int(x_child(node, 0))
    var b = ctx.eval_int(x_child(node, 1))
    if op == E_DIV:
        return Value.from_int(checked_div(a, b))
    return Value.from_int(checked_mod(a, b))


def float_arith[op: Int](a: Float64, b: Float64) raises -> Value:
    if op == E_ADD:
        return Value.from_float(checked_float_add(a, b))
    if op == E_SUB:
        return Value.from_float(checked_float_sub(a, b))
    return Value.from_float(checked_float_mul(a, b))


def int_math[op: Int](a: Int, b: Int) raises -> Value:
    if op == E_ADD:
        return Value.from_int(checked_add(a, b))
    if op == E_SUB:
        return Value.from_int(checked_sub(a, b))
    return Value.from_int(checked_mul(a, b))


def arith[op: Int](mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var a = number_from_value(ctx.eval(x_child(node, 0)))
    var b = number_from_value(ctx.eval(x_child(node, 1)))
    if a.kind == KIND_FLOAT or b.kind == KIND_FLOAT:
        return float_arith[op](number_as_float(a), number_as_float(b))
    return int_math[op](a.int_value, b.int_value)


def e_quot(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var a = number_as_float(number_from_value(ctx.eval(x_child(node, 0))))
    var b = number_as_float(number_from_value(ctx.eval(x_child(node, 1))))
    return Value.from_float(checked_float_quot(a, b))


def compare[op: Int](mut ctx: MachineCtx, node: XMLform) raises -> Value:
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


def value_equal(a: Value, b: Value) raises -> Bool:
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


def equal[op: Int](mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var a = ctx.eval(x_child(node, 0))
    var b = ctx.eval(x_child(node, 1))
    var same = value_equal(a, b)
    if op == E_NE:
        same = not same
    return Value.from_bool(same)


def logic[op: Int](mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var a = ctx.eval_bool(x_child(node, 0))
    if op == E_AND:
        if not a:
            return Value.from_bool(False)
        return Value.from_bool(ctx.eval_bool(x_child(node, 1)))
    if a:
        return Value.from_bool(True)
    return Value.from_bool(ctx.eval_bool(x_child(node, 1)))


def e_not(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    return Value.from_bool(not ctx.eval_bool(x_child(node, 0)))


def e_concat(mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var out = String("")
    for c in node.children():
        out += ctx.eval(c).canonical()
    return Value.from_text(out)


def _codepoints(s: String) raises -> List[String]:
    var out = List[String]()
    for cp in s.codepoint_slices():
        out.append(String(cp))
    return out^


def _eval_string(mut ctx: MachineCtx, node: XMLform, index: Int) raises -> String:
    return ctx.eval(x_child(node, index)).canonical()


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


def string_op[op: Int](mut ctx: MachineCtx, node: XMLform) raises -> Value:
    if op == E_LEN:
        return Value.from_int(len(_codepoints(_eval_string(ctx, node, 0))))
    if op == E_UPPER:
        return Value.from_text(_eval_string(ctx, node, 0).upper())
    if op == E_LOWER:
        return Value.from_text(_eval_string(ctx, node, 0).lower())
    if op == E_TRIM:
        return Value.from_text(String(_eval_string(ctx, node, 0).strip()))
    if op == E_CONTAINS:
        var hay = _eval_string(ctx, node, 0)
        var needle = _eval_string(ctx, node, 1)
        var hit: Optional[Int] = hay.find(needle)
        if hit:
            return Value.from_bool(True)
        return Value.from_bool(False)
    if op == E_STARTS_WITH:
        return Value.from_bool(_starts_with(_eval_string(ctx, node, 0), _eval_string(ctx, node, 1)))
    if op == E_ENDS_WITH:
        return Value.from_bool(_ends_with(_eval_string(ctx, node, 0), _eval_string(ctx, node, 1)))
    if op == E_REPLACE:
        var text = _eval_string(ctx, node, 0)
        var old = _eval_string(ctx, node, 1)
        var new = _eval_string(ctx, node, 2)
        return Value.from_text(text.replace(old, new))
    if op == E_INDEX_OF:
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
    if op == E_SUBSTR:
        var cps = _codepoints(_eval_string(ctx, node, 0))
        var start = ctx.eval_int(x_child(node, 1))
        var length = ctx.eval_int(x_child(node, 2))
        if start < 1 or length < 0:
            fail("arith", "bad substring range", as_optional(node), ctx.steps)
        if start - 1 >= len(cps) or length == 0:
            return Value.from_text(String(""))
        var last = checked_add(start - 1, length)
        if last > len(cps):
            last = len(cps)
        var out = String("")
        for i in range(start - 1, last):
            out += cps[i]
        return Value.from_text(out)
    var path = x_attr(node, "path", "")
    var found = ctx.read(path)
    if not found:
        fail("path", "undefined path '" + path + "'", as_optional(node), ctx.steps)
    var sep = x_attr(node, "sep", "")
    var joined = String("")
    var first = True
    for child in found.value().children():
        if not first:
            joined += sep
        joined += x_text(child)
        first = False
    return Value.from_text(joined)


def rounding[op: Int](n: Value) raises -> Value:
    var num = number_from_value(n)
    if num.kind == KIND_INT:
        return Value.from_int(num.int_value)
    if op == E_TO_FLOAT:
        return Value.from_float(num.float_value)
    return Value.from_int(float_to_int(num.float_value, op))


def convert[op: Int](mut ctx: MachineCtx, node: XMLform) raises -> Value:
    var v = ctx.eval(x_child(node, 0))
    if op == E_TO_FLOAT:
        return Value.from_float(v.as_float())
    return rounding[op](v)
