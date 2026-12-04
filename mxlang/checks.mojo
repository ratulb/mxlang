from mxtree import XMLform
from .common import fail_static, x_attr, x_child, x_tag, x_text
from .fault import is_catchable
from .invokables import caps_allows
from .numbers import parse_int, parse_number
from .paths import child_by_tag, parse_path, path_has_attr, split_root, split_tokens, valid_name
from .registry import CheckCtx


def noop_check(mut ctx: CheckCtx, node: XMLform) raises:
    _ = ctx
    _ = node


def need_attr(node: XMLform, name: String) raises -> String:
    var value = x_attr(node, name, "")
    if value.byte_length() == 0:
        fail_static(node, "<" + x_tag(node) + "> needs a " + name + " attribute")
    return value^


def validate_path_attr(
    node: XMLform,
    name: String,
    required: Bool,
    writable: Bool = False,
    allow_attr: Bool = False,
) raises:
    if not node.hasAttribute(name):
        if required:
            fail_static(node, "<" + x_tag(node) + "> needs a " + name + " attribute")
        return
    var value = x_attr(node, name, "")
    var parts = split_root(value)
    var root = parts[0]
    var rest = parts[1]
    if writable and (root == "$in" or root == "$msg"):
        fail_static(node, "root '" + root + "' is read-only")
    if rest.byte_length() > 0:
        try:
            _ = parse_path(rest)
        except:
            fail_static(node, "invalid " + name + " '" + value + "'")
        if not allow_attr and path_has_attr(rest):
            fail_static(node, "read-only attribute path '" + value + "'")


def check_num(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    try:
        _ = parse_number(node.text())
    except:
        fail_static(node, "<NUM> text is not a valid number")


def check_char(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    var code = need_attr(node, "code")
    try:
        _ = parse_int(code)
    except:
        fail_static(node, "<CHAR> code is not an integer")


def check_count(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    validate_path_attr(node, "path", True)
    if node.hasAttribute("default"):
        var default = x_attr(node, "default", "")
        try:
            _ = parse_int(default)
        except:
            fail_static(node, "<COUNT> default is not an integer")


def check_substr(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    var operands = node.children()
    if len(operands) < 2:
        return
    var start = operands[1]
    if x_tag(start) != "NUM":
        return
    try:
        if parse_int(x_text(start)) != 0:
            return
    except:
        return
    fail_static(start, "<SUBSTR> start is 1-based; use 1 for the first codepoint")


def check_path(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    validate_path_attr(node, "path", True, False, True)


def check_set(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    validate_path_attr(node, "path", True, True)


def check_next(mut env: CheckCtx, node: XMLform) raises:
    if len(env.nodes) == 0:
        fail_static(node, "<next> outside a graph node")
    var target = need_attr(node, "node")
    if not valid_name(target):
        fail_static(node, "bad node target '" + target + "'")
    if target not in env.nodes:
        fail_static(node, "unknown node target '" + target + "'")


def check_send(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    _ = need_attr(node, "to")
    _ = need_attr(node, "type")


def check_invoke_static(mut env: CheckCtx, node: XMLform) raises:
    var name = need_attr(node, "name")
    validate_path_attr(node, "into", True, True)
    var has_from = node.hasAttribute("from")
    var has_expr = False
    for _ in node.children():
        has_expr = True
    if has_from:
        validate_path_attr(node, "from", False)
        if has_expr:
            fail_static(node, "INVOKE_STATIC cannot combine from and expression")
    elif not has_expr:
        fail_static(node, "INVOKE_STATIC needs an expression or from")
    var tool = -1
    try:
        tool = env.invokable.bind(name)
    except:
        fail_static(node, "unknown invokable '" + name + "'")
    var required = env.invokable.caps(tool)
    if not caps_allows(required, env.allowed_caps):
        fail_static(node, "invokable '" + name + "' needs undeclared capabilities")


def check_loop(mut env: CheckCtx, node: XMLform) raises:
    if not env.in_loop:
        fail_static(node, "<" + x_tag(node) + "> outside a loop")


def check_return(mut env: CheckCtx, node: XMLform) raises:
    var has_from = node.hasAttribute("from")
    var has_expr = False
    for _ in node.children():
        has_expr = True
    if has_from:
        validate_path_attr(node, "from", False)
        if env.in_rule:
            fail_static(node, "<RETURN from> is only valid at workflow root")
        if has_expr:
            fail_static(node, "RETURN cannot combine from and expression")
    elif not env.in_rule and not has_expr:
        fail_static(node, "<RETURN> at workflow root needs a value or from")


def check_call(mut env: CheckCtx, node: XMLform) raises:
    var rule = need_attr(node, "rule")
    if rule not in env.rule_params:
        fail_static(node, "unknown rule '" + rule + "'")
    validate_path_attr(node, "in", False)
    validate_path_attr(node, "into", False, True)
    var expected = split_tokens(env.rule_params[rule])
    var got = List[String]()
    for c in node.children():
        if x_tag(c) != "ARG":
            fail_static(c, "unknown child <" + x_tag(c) + "> of <CALL>")
        var name = need_attr(c, "name")
        got.append(name)
    if len(got) != len(expected):
        fail_static(node, "CALL args do not match rule '" + rule + "'")
    for e in expected:
        var count = 0
        for g in got:
            if e == g:
                count += 1
        if count != 1:
            fail_static(node, "CALL args do not match rule '" + rule + "'")


def check_arg(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    _ = need_attr(node, "name")
    var has_expr = False
    for _ in node.children():
        has_expr = True
    if not has_expr:
        fail_static(node, "ARG needs an expression")


def check_foreach(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    validate_path_attr(node, "var", True)
    validate_path_attr(node, "path", True)


def check_copy(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    validate_path_attr(node, "from", True)
    validate_path_attr(node, "to", True, True)
    if node.hasAttribute("as"):
        var rename = x_attr(node, "as", "")
        if not valid_name(rename):
            fail_static(node, "bad copy tag '" + rename + "'")


def check_append(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    validate_path_attr(node, "path", True, True)
    var tag = need_attr(node, "tag")
    if not valid_name(tag):
        fail_static(node, "bad append tag '" + tag + "'")


def check_split(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    validate_path_attr(node, "into", True, True)
    var has_sep = node.hasAttribute("sep")
    var sep_nodes = List[XMLform]()
    for child in node.children():
        if x_tag(child) == "SEP":
            sep_nodes.append(child.copy())
    if len(sep_nodes) > 1:
        fail_static(node, "duplicate split separator")
    if has_sep and len(sep_nodes) > 0:
        fail_static(node, "duplicate split separator")
    if not has_sep and len(sep_nodes) == 0:
        fail_static(node, "SPLIT needs a separator")
    if has_sep and x_attr(node, "sep", "").byte_length() == 0:
        fail_static(node, "empty split separator")
    for sep_node in sep_nodes:
        if len(sep_node.children()) != 1:
            fail_static(sep_node, "SPLIT separator must be one expression")
    if node.hasAttribute("tag"):
        var tag = x_attr(node, "tag", "")
        if tag.byte_length() == 0 or not valid_name(tag):
            fail_static(node, "bad split tag '" + tag + "'")


def check_fail(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    var code_node = x_child(node, 0)
    if x_tag(code_node) != "TEXT":
        fail_static(code_node, "FAIL code must be literal TEXT")
    var code = x_text(code_node)
    if not is_catchable(code):
        fail_static(node, "uncatchable FAIL code '" + code + "'")


def check_try(mut env: CheckCtx, node: XMLform) raises:
    _ = env
    for child in node.children():
        if x_tag(child) == "CATCH":
            var code = x_attr(child, "code", "")
            if code.byte_length() == 0:
                fail_static(child, "CATCH needs a code attribute")
            if code != "*" and not is_catchable(code):
                fail_static(child, "uncatchable CATCH code '" + code + "'")
            if code == "*" :
                pass


