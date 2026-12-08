from mxtree import XMLform, data_limits

comptime NONE = -1
comptime KIND_TEXT = 0
comptime KIND_INT = 1
comptime KIND_FLOAT = 2
comptime KIND_BOOL = 3
comptime MAX_INT: Int = 9223372036854775807
comptime MIN_INT: Int = -9223372036854775808
comptime U63: UInt64 = 9223372036854775808
comptime FLOAT_INT_MIN: Float64 = -9223372036854775808.0
comptime FLOAT_INT_LIMIT: Float64 = 9223372036854775808.0


def parse_data_xml(var source: String) raises -> XMLform:
    return XMLform.parse(source^, data_limits())


# Shared pre-order element walk. Moved here from `link_unit.mojo` and
# `validate_unit.mojo`, which each carried an identical private
# `_collect_elements`; both now call this exported helper instead.
def collect_elements_preorder(node: XMLform, mut out: List[XMLform]) raises:
    var pending = List[XMLform]()
    pending.append(node.copy())
    while len(pending) > 0:
        var current = pending.pop()
        out.append(current.copy())
        var children = List[XMLform]()
        for child in current.children():
            children.append(child.copy())
        var i = len(children) - 1
        while i >= 0:
            pending.append(children[i].copy())
            i -= 1


def fnv1a(text: String) -> String:
    var h: UInt64 = 14695981039346656037
    for b in text.bytes():
        h ^= UInt64(b)
        h *= 1099511628211
    return String(h)


comptime E_NUM = 0
comptime E_TEXT = 1
comptime E_GET = 2
comptime E_EXISTS = 3
comptime E_ADD = 4
comptime E_SUB = 5
comptime E_MUL = 6
comptime E_DIV = 7
comptime E_MOD = 8
comptime E_GT = 9
comptime E_LT = 10
comptime E_GE = 11
comptime E_LE = 12
comptime E_EQ = 13
comptime E_NE = 14
comptime E_AND = 15
comptime E_OR = 16
comptime E_NOT = 17
comptime E_CONCAT = 18
comptime E_QUOT = 19
comptime E_TO_FLOAT = 20
comptime E_FLOOR = 21
comptime E_CEIL = 22
comptime E_ROUND = 23
comptime E_TRUNC = 24
comptime E_LEN = 25
comptime E_SUBSTR = 26
comptime E_CONTAINS = 27
comptime E_STARTS_WITH = 28
comptime E_ENDS_WITH = 29
comptime E_UPPER = 30
comptime E_LOWER = 31
comptime E_TRIM = 32
comptime E_REPLACE = 33
comptime E_INDEX_OF = 34
comptime E_JOIN = 35

comptime STATUS_RUNNING = 0
comptime STATUS_DONE = 1
comptime STATUS_FAULTED = 2
comptime STATUS_EFFECT = 3
comptime STATUS_SUSPENDED = 4
comptime STATUS_ABORTED = 5
comptime STATUS_FAILED = STATUS_FAULTED

def x_tag(n: XMLform) raises -> String:
    return String(n.tag())


def x_text(n: XMLform) raises -> String:
    return n.text()


def x_set_text(n: XMLform, s: String) raises:
    _ = n.setText(s)


def x_attr(n: XMLform, key: String, default: String) raises -> String:
    return n.getAttribute(key, default)


def x_count(n: XMLform) raises -> Int:
    return len(n)


def x_child(n: XMLform, i: Int) raises -> XMLform:
    return n.child(i)


def as_optional(n: XMLform) -> Optional[XMLform]:
    return Optional[XMLform](n.copy())


def fail(code: String, message: String, node: Optional[XMLform], step: Int) raises:
    var msg = code + ": " + message
    if node:
        var n = node.value().copy()
        var pos = n.position()
        if pos:
            msg += " at " + String(pos.value()[0]) + ":" + String(pos.value()[1])
        msg += " in <" + x_tag(n) + ">"
        if n.hasAttribute("id"):
            msg += " id=" + x_attr(n, "id", "")
    if step >= 0:
        msg += " [step " + String(step) + "]"
    raise Error(msg)
