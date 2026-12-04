from mxtree import XMLform
from .checks import (
    check_append,
    check_arg,
    check_call,
    check_char,
    check_count,
    check_copy,
    check_fail,
    check_foreach,
    check_invoke_static,
    check_loop,
    check_next,
    check_num,
    check_path,
    check_return,
    check_send,
    check_set,
    check_split,
    check_substr,
    check_try,
    noop_check,
)
from .common import (
    E_ADD,
    E_AND,
    E_CEIL,
    E_CONCAT,
    E_CONTAINS,
    E_DIV,
    E_ENDS_WITH,
    E_EQ,
    E_EXISTS,
    E_FLOOR,
    E_GE,
    E_GET,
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
    E_NOT,
    E_NUM,
    E_OR,
    E_REPLACE,
    E_QUOT,
    E_ROUND,
    E_STARTS_WITH,
    E_SUB,
    E_SUBSTR,
    E_TEXT,
    E_TRIM,
    E_UPPER,
    E_TO_FLOAT,
    E_TRUNC,
    POS_EXPR,
    POS_STMT,
    S_BREAK,
    S_CALL,
    S_CONTINUE,
    S_FAIL,
    S_FOR,
    S_HALT,
    S_IF,
    S_NEXT,
    S_PRINT,
    S_RETURN,
    S_SEND,
    S_SEQ,
    S_SPLIT,
    S_TRY,
    S_WHILE,
    SIG_BREAK,
    SIG_CONTINUE,
    SIG_HALT,
)
from .grammar import validate_all
from .invokables import CAP_ALL, InvokableTable
from .numbers import parse_number
from .ops_expr import (
    arith,
    e_char,
    e_concat,
    e_count,
    e_exists,
    e_get,
    e_not,
    e_num,
    e_quot,
    e_text,
    equal,
    int_arith,
    logic,
    string_op,
    compare as compare_expr,
    convert as convert_expr,
)
from .ops_stmt import (
    do_append,
    do_call,
    do_copy,
    do_fail,
    do_for,
    do_foreach,
    do_if,
    do_invoke_static,
    do_next,
    do_print,
    do_remove,
    do_return,
    do_send,
    do_seq,
    do_set,
    do_split,
    do_try,
    do_while,
    signal_handler,
)
from .paths import parse_path, split_root
from .registry import Registry


struct CheckIds(Copyable, Movable):
    var num: Int
    var path: Int
    var set: Int
    var next: Int
    var send: Int
    var invoke: Int
    var loop: Int
    var ret: Int
    var call: Int
    var arg: Int
    var none: Int
    var foreach: Int
    var copy_check: Int
    var append: Int
    var split: Int
    var fail: Int
    var try_check: Int
    var char_check: Int
    var count: Int
    var substr: Int

    def __init__(
        out self,
        num: Int,
        path: Int,
        set: Int,
        next: Int,
        send: Int,
        invoke: Int,
        loop: Int,
        ret: Int,
        call: Int,
        arg: Int,
        none: Int,
        foreach: Int,
        copy_check: Int,
        append: Int,
        split: Int,
        fail: Int,
        try_check: Int,
        char_check: Int,
        count: Int,
        substr: Int,
    ):
        self.num = num
        self.path = path
        self.set = set
        self.next = next
        self.send = send
        self.invoke = invoke
        self.loop = loop
        self.ret = ret
        self.call = call
        self.arg = arg
        self.none = none
        self.foreach = foreach
        self.copy_check = copy_check
        self.append = append
        self.split = split
        self.fail = fail
        self.try_check = try_check
        self.char_check = char_check
        self.count = count
        self.substr = substr


def register_checks(mut reg: Registry) -> CheckIds:
    return CheckIds(
        reg.register_check(check_num),
        reg.register_check(check_path),
        reg.register_check(check_set),
        reg.register_check(check_next),
        reg.register_check(check_send),
        reg.register_check(check_invoke_static),
        reg.register_check(check_loop),
        reg.register_check(check_return),
        reg.register_check(check_call),
        reg.register_check(check_arg),
        reg.register_check(noop_check),
        reg.register_check(check_foreach),
        reg.register_check(check_copy),
        reg.register_check(check_append),
        reg.register_check(check_split),
        reg.register_check(check_fail),
        reg.register_check(check_try),
        reg.register_check(check_char),
        reg.register_check(check_count),
        reg.register_check(check_substr),
    )


def register_decls(mut reg: Registry, checks: CheckIds):
    reg.register_decl("workflow", "name version entry", "")
    reg.register_decl("xrules", "", "xrule*", checks.none)
    reg.register_decl("xrule", "name params effects", "S*", checks.none)
    reg.register_decl("start", "name", "S*", checks.none)
    reg.register_decl("node", "name", "S*", checks.none)
    reg.register_decl("decision", "name", "S*", checks.none)
    reg.register_decl("end", "name", "", checks.none)
    reg.register_clause("THEN", "", "S*", checks.none)
    reg.register_clause("ELSE", "", "S*", checks.none)
    reg.register_clause("BODY", "", "S*", checks.none)
    reg.register_clause("FROM", "", "E", checks.none)
    reg.register_clause("SEP", "", "E", checks.none)
    reg.register_clause("TO", "", "E", checks.none)
    reg.register_clause("ARG", "name", "E", checks.arg)
    reg.register_clause("CATCH", "code", "S*", checks.none)
    reg.register_clause("FINALLY", "", "S*", checks.none)


def register_stmts(mut reg: Registry, checks: CheckIds):
    _ = reg.register_stmt("SEQ", "id", "S*", do_seq, checks.none)
    _ = reg.register_stmt("SET", "path id", "E", do_set, checks.set)
    _ = reg.register_stmt("COPY", "from to as id", "", do_copy, checks.copy_check)
    _ = reg.register_stmt("APPEND", "path tag id", "E", do_append, checks.append)
    _ = reg.register_stmt("REMOVE", "path id", "", do_remove, checks.set)
    _ = reg.register_stmt("SPLIT", "sep into id tag", "SEP? E", do_split, checks.split)
    _ = reg.register_stmt("FAIL", "id", "E E", do_fail, checks.fail)
    _ = reg.register_stmt(
        "TRY", "id", "BODY CATCH* FINALLY?", do_try, checks.try_check
    )
    _ = reg.register_stmt("PRINT", "id", "E", do_print, checks.none)
    _ = reg.register_stmt("IF", "id", "E THEN ELSE?", do_if, checks.none)
    _ = reg.register_stmt("WHILE", "id", "E BODY", do_while, checks.none)
    _ = reg.register_stmt("FOR", "var id", "FROM TO BODY", do_for, checks.none)
    _ = reg.register_stmt(
        "FOREACH", "var path id", "BODY", do_foreach, checks.foreach
    )
    _ = reg.register_stmt(
        "BREAK", "id", "", signal_handler[SIG_BREAK], checks.loop
    )
    _ = reg.register_stmt(
        "CONTINUE", "id", "", signal_handler[SIG_CONTINUE], checks.loop
    )
    _ = reg.register_stmt("RETURN", "from id", "E?", do_return, checks.ret)
    _ = reg.register_stmt(
        "HALT", "id", "", signal_handler[SIG_HALT], checks.none
    )
    _ = reg.register_stmt("CALL", "in rule into id", "ARG*", do_call, checks.call)
    _ = reg.register_stmt("next", "node id", "", do_next, checks.next)
    _ = reg.register_stmt("SEND", "to type corr id", "E", do_send, checks.send)
    _ = reg.register_stmt(
        "INVOKE_STATIC", "name into id from", "E?", do_invoke_static, checks.invoke
    )


def register_exprs(mut reg: Registry, checks: CheckIds):
    _ = reg.register_expr("NUM", "", "", e_num, checks.num)
    _ = reg.register_expr("TEXT", "", "", e_text, checks.none)
    _ = reg.register_expr("CHAR", "code", "", e_char, checks.char_check)
    _ = reg.register_expr("GET", "path default", "", e_get, checks.path)
    _ = reg.register_expr("EXISTS", "path", "", e_exists, checks.path)
    _ = reg.register_expr("COUNT", "path default", "", e_count, checks.count)
    _ = reg.register_expr("LEN", "", "E", string_op[E_LEN], checks.none)
    _ = reg.register_expr(
        "SUBSTR", "", "E E E", string_op[E_SUBSTR], checks.substr
    )
    _ = reg.register_expr("CONTAINS", "", "E E", string_op[E_CONTAINS], checks.none)
    _ = reg.register_expr("STARTS_WITH", "", "E E", string_op[E_STARTS_WITH], checks.none)
    _ = reg.register_expr("ENDS_WITH", "", "E E", string_op[E_ENDS_WITH], checks.none)
    _ = reg.register_expr("UPPER", "", "E", string_op[E_UPPER], checks.none)
    _ = reg.register_expr("LOWER", "", "E", string_op[E_LOWER], checks.none)
    _ = reg.register_expr("TRIM", "", "E", string_op[E_TRIM], checks.none)
    _ = reg.register_expr("REPLACE", "", "E E E", string_op[E_REPLACE], checks.none)
    _ = reg.register_expr("INDEX_OF", "", "E E", string_op[E_INDEX_OF], checks.none)
    _ = reg.register_expr("JOIN", "path sep", "", string_op[E_JOIN], checks.path)
    _ = reg.register_expr("ADD", "", "E E", arith[E_ADD], checks.none)
    _ = reg.register_expr("SUB", "", "E E", arith[E_SUB], checks.none)
    _ = reg.register_expr("MUL", "", "E E", arith[E_MUL], checks.none)
    _ = reg.register_expr("DIV", "", "E E", int_arith[E_DIV], checks.none)
    _ = reg.register_expr("MOD", "", "E E", int_arith[E_MOD], checks.none)
    _ = reg.register_expr("GT", "", "E E", compare_expr[E_GT], checks.none)
    _ = reg.register_expr("LT", "", "E E", compare_expr[E_LT], checks.none)
    _ = reg.register_expr("GE", "", "E E", compare_expr[E_GE], checks.none)
    _ = reg.register_expr("LE", "", "E E", compare_expr[E_LE], checks.none)
    _ = reg.register_expr("EQ", "", "E E", equal[E_EQ], checks.none)
    _ = reg.register_expr("NE", "", "E E", equal[E_NE], checks.none)
    _ = reg.register_expr("AND", "", "E E", logic[E_AND], checks.none)
    _ = reg.register_expr("OR", "", "E E", logic[E_OR], checks.none)
    _ = reg.register_expr("NOT", "", "E", e_not, checks.none)
    _ = reg.register_expr("CONCAT", "", "E*", e_concat, checks.none)
    _ = reg.register_expr("QUOT", "", "E E", e_quot, checks.none)
    _ = reg.register_expr("TO_FLOAT", "", "E", convert_expr[E_TO_FLOAT], checks.none)
    _ = reg.register_expr("FLOOR", "", "E", convert_expr[E_FLOOR], checks.none)
    _ = reg.register_expr("CEIL", "", "E", convert_expr[E_CEIL], checks.none)
    _ = reg.register_expr("ROUND", "", "E", convert_expr[E_ROUND], checks.none)
    _ = reg.register_expr("TRUNC", "", "E", convert_expr[E_TRUNC], checks.none)


def builtin_registry() -> Registry:
    return builtin_registry(InvokableTable(), CAP_ALL)


def builtin_registry(
    invokable: InvokableTable, allowed_caps: Int = CAP_ALL
) -> Registry:
    var reg = Registry(invokable.copy(), allowed_caps)
    var checks = register_checks(reg)
    register_decls(reg, checks)
    register_stmts(reg, checks)
    register_exprs(reg, checks)
    return reg^


def validate(program: XMLform) raises:
    var registry = builtin_registry()
    validate_all(program, None, registry)


def validate(program: XMLform, rules: Optional[XMLform]) raises:
    var registry = builtin_registry()
    validate_all(program, rules, registry)


def validate(
    program: XMLform,
    rules: Optional[XMLform],
    registry: Registry,
) raises:
    validate_all(program, rules, registry)


def validate_path_attr_for_effect(path: String) raises:
    if path.byte_length() == 0:
        raise Error("path: empty effect target")
    var parts = split_root(path)
    var root = parts[0]
    var rest = parts[1]
    if root == "$in" or root == "$msg":
        raise Error("path: root '" + root + "' is read-only")
    if rest.byte_length() > 0:
        _ = parse_path(rest)
