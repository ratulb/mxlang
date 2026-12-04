from mxtree import Limits, XMLform, data_limits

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


comptime POS_STMT = 0
comptime POS_EXPR = 1
comptime POS_CLAUSE = 2
comptime POS_DECL = 3

comptime S_SEQ = 0
comptime S_SET = 1
comptime S_PRINT = 2
comptime S_IF = 3
comptime S_WHILE = 4
comptime S_FOR = 5
comptime S_BREAK = 6
comptime S_CONTINUE = 7
comptime S_RETURN = 8
comptime S_HALT = 9
comptime S_CALL = 10
comptime S_NEXT = 11
comptime S_SEND = 12
comptime S_INVOKE_STATIC = 13
comptime S_FOREACH = 14
comptime S_COUNT = 15
comptime S_COPY = 16
comptime S_APPEND = 17
comptime S_REMOVE = 18
comptime S_SPLIT = 19
comptime S_FAIL = 20
comptime S_TRY = 21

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

comptime SIG_NEXT = 0
comptime SIG_ENTER = 1
comptime SIG_WHILE = 2
comptime SIG_FOR = 3
comptime SIG_CALL = 4
comptime SIG_HALT = 5
comptime SIG_BREAK = 6
comptime SIG_CONTINUE = 7
comptime SIG_RETURN = 8
comptime SIG_TRANSITION = 9
comptime SIG_FOREACH = 10
comptime SIG_TRY = 11

comptime FR_BLOCK = 0
comptime FR_WHILE = 1
comptime FR_FOR = 2
comptime FR_CALL = 3
comptime FR_GRAPH = 4
comptime FR_FOREACH = 5
comptime FR_TRY = 6
comptime FR_CATCH = 7
comptime FR_FINALLY = 8

comptime STATUS_RUNNING = 0
comptime STATUS_DONE = 1
comptime STATUS_FAULTED = 2
comptime STATUS_EFFECT = 3
comptime STATUS_SUSPENDED = 4
comptime STATUS_ABORTED = 5
comptime STATUS_FAILED = STATUS_FAULTED

comptime DOC_PROGRAM = 0
comptime DOC_RULES = 1

comptime DEFAULT_FUEL = 100000
comptime DEFAULT_MAX_CALL_DEPTH = 64
comptime DEFAULT_MAX_OUTPUT_BYTES = 1048576


struct MachineLimits(Copyable, Movable, ImplicitlyCopyable):
    var fuel: Int
    var max_call_depth: Int
    var max_output_bytes: Int

    def __init__(
        out self,
        fuel: Int = DEFAULT_FUEL,
        max_call_depth: Int = DEFAULT_MAX_CALL_DEPTH,
        max_output_bytes: Int = DEFAULT_MAX_OUTPUT_BYTES,
    ):
        self.fuel = fuel
        self.max_call_depth = max_call_depth
        self.max_output_bytes = max_output_bytes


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


def x_add(n: XMLform, tag: String) raises -> XMLform:
    return n.addElement(tag)


def arena_key(n: XMLform) -> Int:
    return n.arena_key()


def as_optional(n: XMLform) -> Optional[XMLform]:
    return Optional[XMLform](n.copy())


def fail_static(node: XMLform, message: String) raises:
    var prefix = String("")
    var pos = node.position()
    if pos:
        prefix = String(pos.value()[0]) + ":" + String(pos.value()[1]) + ": "
    raise Error(prefix + "static: " + message)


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
