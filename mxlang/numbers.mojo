from std.math import ceil, floor, round, trunc
from std.utils.numerics import isfinite
from .common import (
    E_CEIL,
    E_FLOOR,
    E_ROUND,
    E_TRUNC,
    FLOAT_INT_LIMIT,
    FLOAT_INT_MIN,
    KIND_BOOL,
    KIND_FLOAT,
    KIND_INT,
    KIND_TEXT,
    MAX_INT,
    MIN_INT,
    U63,
)


def num_is_ws(c: UInt8) -> Bool:
    return c == 32 or c == 9 or c == 10 or c == 13 or c == 11 or c == 12


struct Value(Copyable, Movable):
    var kind: Int
    var text: String
    var number: Int
    var floating: Float64
    var flag: Bool

    def __init__(out self):
        self.kind = KIND_TEXT
        self.text = String("")
        self.number = 0
        self.floating = 0.0
        self.flag = False

    @staticmethod
    def from_text(s: String) -> Value:
        var v = Value()
        v.kind = KIND_TEXT
        v.text = s.copy()
        return v^

    @staticmethod
    def from_int(i: Int) -> Value:
        var v = Value()
        v.kind = KIND_INT
        v.number = i
        return v^

    @staticmethod
    def from_float(f: Float64) raises -> Value:
        checked_finite(f)
        var v = Value()
        v.kind = KIND_FLOAT
        v.floating = f
        return v^

    @staticmethod
    def from_bool(b: Bool) -> Value:
        var v = Value()
        v.kind = KIND_BOOL
        v.flag = b
        return v^

    def canonical(self) raises -> String:
        if self.kind == KIND_INT:
            return String(self.number)
        if self.kind == KIND_FLOAT:
            return canonical_float(self.floating)
        if self.kind == KIND_BOOL:
            if self.flag:
                return String("true")
            return String("false")
        return self.text.copy()

    def as_int(self) raises -> Int:
        if self.kind == KIND_INT:
            return self.number
        if self.kind == KIND_TEXT:
            return parse_int(self.text)
        raise Error("type: expected INT")

    def as_float(self) raises -> Float64:
        return number_as_float(self.as_number())

    def as_number(self) raises -> Number:
        return number_from_value(self)

    def as_bool(self) raises -> Bool:
        if self.kind == KIND_BOOL:
            return self.flag
        if self.kind == KIND_TEXT:
            if self.text == "true":
                return True
            if self.text == "false":
                return False
        raise Error("type: expected BOOL")

def parse_int(s: String) raises -> Int:
    var b = s.as_bytes()
    var i = 0
    while i < len(b) and num_is_ws(b[i]):
        i += 1
    var neg = False
    if i < len(b) and (b[i] == 43 or b[i] == 45):
        neg = b[i] == 45
        i += 1
    var acc: UInt64 = 0
    var digits = 0
    var limit: UInt64 = U63 if neg else U63 - 1
    while i < len(b):
        var c = b[i]
        if c < 48 or c > 57:
            raise Error("type: not an integer: '" + s + "'")
        var d = UInt64(c - 48)
        if acc > (limit - d) // 10:
            raise Error("arith: integer overflow")
        acc = acc * 10 + d
        digits += 1
        i += 1
    if digits == 0:
        raise Error("type: not an integer: '" + s + "'")
    while i < len(b) and num_is_ws(b[i]):
        i += 1
    if i != len(b):
        raise Error("type: not an integer: '" + s + "'")
    if neg:
        if acc == U63:
            return MIN_INT
        return -Int(acc)
    return Int(acc)


struct Number(Copyable, Movable):
    var kind: Int
    var int_value: Int
    var float_value: Float64

    def __init__(out self, kind: Int, int_value: Int, float_value: Float64):
        self.kind = kind
        self.int_value = int_value
        self.float_value = float_value


def parse_number(s: String) raises -> Number:
    var b = s.as_bytes()
    var i = 0
    while i < len(b) and num_is_ws(b[i]):
        i += 1
    if i < len(b) and (b[i] == 43 or b[i] == 45):
        i += 1
    var digits = 0
    while i < len(b) and b[i] >= 48 and b[i] <= 57:
        digits += 1
        i += 1
    var is_float = False
    if i < len(b) and b[i] == 46:
        is_float = True
        i += 1
        while i < len(b) and b[i] >= 48 and b[i] <= 57:
            digits += 1
            i += 1
    if i < len(b) and (b[i] == 101 or b[i] == 69):
        is_float = True
        i += 1
        if i < len(b) and (b[i] == 43 or b[i] == 45):
            i += 1
        var exponent_digits = 0
        while i < len(b) and b[i] >= 48 and b[i] <= 57:
            exponent_digits += 1
            i += 1
        if exponent_digits == 0:
            raise Error("type: not a number: '" + s + "'")
    while i < len(b) and num_is_ws(b[i]):
        i += 1
    if digits == 0 or i != len(b):
        raise Error("type: not a number: '" + s + "'")
    if not is_float:
        return Number(KIND_INT, parse_int(s), 0.0)
    var f = Float64(s)
    checked_finite(f)
    return Number(KIND_FLOAT, 0, f)


def checked_finite(f: Float64) raises:
    if not isfinite(f):
        raise Error("arith: non-finite float")


def canonical_float(f: Float64) raises -> String:
    checked_finite(f)
    return String(f)


def checked_float_from_int(i: Int) raises -> Float64:
    var f = Float64(i)
    checked_finite(f)
    return f


def checked_float_add(a: Float64, b: Float64) raises -> Float64:
    var out = a + b
    checked_finite(out)
    return out


def checked_float_sub(a: Float64, b: Float64) raises -> Float64:
    var out = a - b
    checked_finite(out)
    return out


def checked_float_mul(a: Float64, b: Float64) raises -> Float64:
    var out = a * b
    checked_finite(out)
    return out


def checked_float_quot(a: Float64, b: Float64) raises -> Float64:
    if b == 0.0:
        raise Error("arith: division by zero")
    var out = a / b
    checked_finite(out)
    return out


def float_to_int(f: Float64, mode: Int) raises -> Int:
    checked_finite(f)
    var rounded: Float64
    if mode == E_FLOOR:
        rounded = floor(f)
    elif mode == E_CEIL:
        rounded = ceil(f)
    elif mode == E_ROUND:
        rounded = round(f)
    else:
        rounded = trunc(f)
    checked_finite(rounded)
    if rounded < FLOAT_INT_MIN or rounded >= FLOAT_INT_LIMIT:
        raise Error("arith: float outside INT range")
    return Int(rounded)


def number_from_value(v: Value) raises -> Number:
    if v.kind == KIND_INT:
        return Number(KIND_INT, v.number, 0.0)
    if v.kind == KIND_FLOAT:
        checked_finite(v.floating)
        return Number(KIND_FLOAT, 0, v.floating)
    if v.kind == KIND_TEXT:
        return parse_number(v.text)
    raise Error("type: expected number")


def number_as_float(n: Number) raises -> Float64:
    if n.kind == KIND_FLOAT:
        checked_finite(n.float_value)
        return n.float_value
    return checked_float_from_int(n.int_value)


def compare_int_float(i: Int, f: Float64) raises -> Int:
    checked_finite(f)
    if i == MIN_INT and f == FLOAT_INT_MIN:
        return 0
    if f >= FLOAT_INT_LIMIT:
        return -1
    if f < FLOAT_INT_MIN:
        return 1
    var trunc_value = Int(f)
    if i < trunc_value:
        return -1
    if i > trunc_value:
        return 1
    var as_float = checked_float_from_int(i)
    if f < as_float:
        return -1
    if f > as_float:
        return 1
    return 0


def numbers_equal(a: Number, b: Number) raises -> Bool:
    if a.kind == KIND_INT and b.kind == KIND_INT:
        return a.int_value == b.int_value
    if a.kind == KIND_FLOAT and b.kind == KIND_FLOAT:
        return a.float_value == b.float_value
    if a.kind == KIND_INT:
        return compare_int_float(a.int_value, b.float_value) == 0
    return compare_int_float(b.int_value, a.float_value) == 0


def compare_numbers_ordered(a: Number, b: Number) raises -> Int:
    if a.kind == KIND_FLOAT or b.kind == KIND_FLOAT:
        var x = number_as_float(a)
        var y = number_as_float(b)
        if x < y:
            return -1
        if x > y:
            return 1
        return 0
    if a.int_value < b.int_value:
        return -1
    if a.int_value > b.int_value:
        return 1
    return 0


def _magnitude(a: Int) -> UInt64:
    if a < 0:
        return UInt64(-(a + 1)) + 1
    return UInt64(a)


def checked_add(a: Int, b: Int) raises -> Int:
    if b > 0 and a > MAX_INT - b:
        raise Error("arith: integer overflow")
    if b < 0 and a < MIN_INT - b:
        raise Error("arith: integer overflow")
    return a + b


def checked_sub(a: Int, b: Int) raises -> Int:
    if b > 0 and a < MIN_INT + b:
        raise Error("arith: integer overflow")
    if b < 0 and a > MAX_INT + b:
        raise Error("arith: integer overflow")
    return a - b


def checked_mul(a: Int, b: Int) raises -> Int:
    if a == 0 or b == 0:
        return 0
    var neg = (a < 0) != (b < 0)
    var ua = _magnitude(a)
    var ub = _magnitude(b)
    var limit: UInt64 = U63 if neg else U63 - 1
    if ua > limit // ub:
        raise Error("arith: integer overflow")
    var mag = ua * ub
    if neg:
        if mag == U63:
            return MIN_INT
        return -Int(mag)
    return Int(mag)


def checked_div(a: Int, b: Int) raises -> Int:
    if b == 0:
        raise Error("arith: division by zero")
    if a == MIN_INT and b == -1:
        raise Error("arith: integer overflow")
    return a // b


def checked_mod(a: Int, b: Int) raises -> Int:
    if b == 0:
        raise Error("arith: division by zero")
    if a == MIN_INT and b == -1:
        raise Error("arith: integer overflow")
    return a % b
