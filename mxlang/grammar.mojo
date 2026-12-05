from mxtree import XMLform
from .checks import noop_check
from .common import (
    POS_CLAUSE,
    POS_DECL,
    POS_EXPR,
    POS_STMT,
    fail_static,
    x_attr,
    x_child,
    x_tag,
)
from .numbers import parse_int, parse_number
from .paths import child_by_tag, has_token, parse_path, split_root, split_tokens, valid_name
from .registry import CheckCtx, LegacyOpSpec, Registry


comptime GT_EXPR = 0
comptime GT_STMT = 1
comptime GT_LITERAL = 2
comptime GT_CLAUSE = 3
comptime G_ONE = 0
comptime G_OPT = 1
comptime G_MANY = 2


struct GrammarToken(Copyable, Movable):
    var name: String
    var kind: Int
    var quant: Int

    def __init__(out self, name: String, kind: Int, quant: Int = G_ONE):
        self.name = name.copy()
        self.kind = kind
        self.quant = quant


def same_ignore_case(a: String, b: String) -> Bool:
    if a.byte_length() != b.byte_length():
        return False
    var x = a.as_bytes()
    var y = b.as_bytes()
    for i in range(len(x)):
        var p = x[i]
        var q = y[i]
        if p >= 97 and p <= 122:
            p -= 32
        if q >= 97 and q <= 122:
            q -= 32
        if p != q:
            return False
    return True


def hint_for(tag: String, registry: Registry) raises -> String:
    for spec in registry.specs:
        if same_ignore_case(tag, spec.tag):
            return spec.tag.copy()
    return String("")


def need_attr(node: XMLform, name: String) raises -> String:
    var value = x_attr(node, name, "")
    if value.byte_length() == 0:
        fail_static(node, "<" + x_tag(node) + "> needs a " + name + " attribute")
    return value^


def need_clause(node: XMLform, name: String) raises -> XMLform:
    var hit = child_by_tag(node, name)
    if not hit:
        fail_static(node, "<" + x_tag(node) + "> needs a <" + name + "> child")
    return hit.value().copy()


def validate_path_attr(
    node: XMLform,
    name: String,
    required: Bool,
    writable: Bool = False,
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


def check_ids(node: XMLform, mut seen: Dict[String, Int]) raises:
    for c in node.children():
        if c.hasAttribute("id"):
            var id = x_attr(c, "id", "")
            if id in seen:
                fail_static(c, "duplicate statement id '" + id + "'")
            seen[id] = 1
        check_ids(c, seen)


def collect_rules(rules: XMLform) raises -> Dict[String, String]:
    var out = Dict[String, String]()
    if x_tag(rules) != "xrules":
        fail_static(rules, "rule document root must be <xrules>")
    for rule in rules.children():
        if x_tag(rule) != "xrule":
            fail_static(rule, "unknown child <" + x_tag(rule) + "> of <xrules>")
        var name = need_attr(rule, "name")
        if name in out:
            fail_static(rule, "duplicate rule name '" + name + "'")
        var names = split_tokens(x_attr(rule, "params", ""))
        for i in range(len(names)):
            if not valid_name(names[i]):
                fail_static(rule, "bad parameter name '" + names[i] + "'")
            for j in range(i):
                if names[i] == names[j]:
                    fail_static(rule, "duplicate parameter '" + names[i] + "'")
        out[name] = x_attr(rule, "params", "")
    return out^


def is_node_tag(tag: String) -> Bool:
    return tag == "start" or tag == "node" or tag == "decision" or tag == "end"


def make_nodes(program: XMLform) raises -> Dict[String, XMLform]:
    var nodes = Dict[String, XMLform]()
    for child in program.children():
        var tag = x_tag(child)
        if not is_node_tag(tag):
            continue
        var name = need_attr(child, "name")
        if not valid_name(name):
            fail_static(child, "bad node name '" + name + "'")
        if name in nodes:
            fail_static(child, "duplicate node name '" + name + "'")
        nodes[name] = child.copy()
    return nodes^


def make_entry(program: XMLform, nodes: Dict[String, XMLform]) raises -> String:
    if program.hasAttribute("entry"):
        var name = need_attr(program, "entry")
        if name not in nodes:
            fail_static(program, "entry node '" + name + "' does not exist")
        return name
    for child in program.children():
        if x_tag(child) == "start":
            return x_attr(child, "name", "")
    for child in program.children():
        if is_node_tag(x_tag(child)):
            return x_attr(child, "name", "")
    return String("")


def parse_grammar(text: String) raises -> List[GrammarToken]:
    var out = List[GrammarToken]()
    for item in split_tokens(text):
        var name = item.copy()
        var quant = G_ONE
        var last = item.as_bytes()[len(item.as_bytes()) - 1]
        if last == 63:
            name = String(item[byte=0 : item.byte_length() - 1])
            quant = G_OPT
        elif last == 42:
            name = String(item[byte=0 : item.byte_length() - 1])
            quant = G_MANY
        var kind = GT_LITERAL
        if name == "E":
            kind = GT_EXPR
        elif name == "S":
            kind = GT_STMT
        elif name == "C":
            kind = GT_CLAUSE
        out.append(GrammarToken(name, kind, quant))
    return out^


def token_pos(token: GrammarToken) -> Int:
    if token.kind == GT_EXPR:
        return POS_EXPR
    if token.kind == GT_STMT:
        return POS_STMT
    return POS_CLAUSE


def can_match(child: XMLform, token: GrammarToken, registry: Registry) raises -> Bool:
    var tag = x_tag(child)
    if tag == "LITERAL":
        return token.kind == GT_EXPR or token.kind == GT_STMT
    if token.kind == GT_LITERAL:
        return tag == token.name
    var spec = registry.spec(tag)
    if not spec:
        fail_static(child, "unknown tag <" + tag + ">")
    if token.kind == GT_CLAUSE:
        return spec.value().pos == POS_CLAUSE
    return spec.value().pos == token_pos(token)


def check_attrs(node: XMLform, spec: LegacyOpSpec) raises:
    for name in node.attributeNames():
        if not has_token(spec.attrs, name):
            fail_static(node, "unknown attribute '" + name + "' on <" + spec.tag + ">")


def check_grammar(node: XMLform, spec: LegacyOpSpec, registry: Registry, mut env: CheckCtx) raises:
    var kids = List[XMLform]()
    for c in node.children():
        kids.append(c.copy())
    var tokens = parse_grammar(spec.grammar)
    var min_kids = 0
    var max_kids = 0
    var bounded = True
    for t in tokens:
        if t.quant == G_ONE:
            min_kids += 1
            max_kids += 1
        elif t.quant == G_OPT:
            max_kids += 1
        else:
            bounded = False
    var ti = 0
    var ki = 0
    while ti < len(tokens):
        var token = tokens[ti].copy()
        if token.quant == G_MANY:
            while ki < len(kids) and can_match(kids[ki], token, registry):
                validate_node(kids[ki], token_pos(token), registry, env)
                ki += 1
            ti += 1
            continue
        if ki >= len(kids):
            if token.quant == G_OPT:
                ti += 1
                continue
            fail_static(
                node,
                "<" + spec.tag + "> needs at least " + String(min_kids) + " child(ren)",
            )
        if can_match(kids[ki], token, registry):
            validate_node(kids[ki], token_pos(token), registry, env)
            ki += 1
            ti += 1
            continue
        if token.quant == G_OPT:
            ti += 1
            continue
        fail_static(kids[ki], "unexpected child <" + x_tag(kids[ki]) + "> of <" + spec.tag + ">")
    if bounded and ki < len(kids):
        fail_static(
            node,
            "<" + spec.tag + "> needs at most " + String(max_kids) + " child(ren)",
        )


def validate_node(
    node: XMLform,
    expected: Int,
    registry: Registry,
    mut env: CheckCtx,
) raises:
    var tag = x_tag(node)
    if tag == "LITERAL":
        return
    var found = registry.spec(tag)
    if not found:
        var hint = hint_for(tag, registry)
        var msg = "unknown tag <" + tag + ">"
        if hint.byte_length() > 0:
            msg += "; did you mean <" + hint + ">?"
        fail_static(node, msg)
    var spec = found.value().copy()
    if spec.pos != expected:
        if expected == POS_EXPR:
            fail_static(node, "<" + tag + "> is not an expression")
        fail_static(node, "<" + tag + "> is not a statement")
    check_attrs(node, spec)
    var saved_loop = env.in_loop
    if (tag == "WHILE") or (tag == "FOR") or (tag == "FOREACH"):
        env.in_loop = True
    check_grammar(node, spec, registry, env)
    env.in_loop = saved_loop
    if spec.check >= 0:
        var check = registry.checks[spec.check]
        check(env, node)


def validate_program(program: XMLform, registry: Registry, mut env: CheckCtx) raises:
    if x_tag(program) != "workflow":
        fail_static(program, "program root must be <workflow>")
    var found = registry.spec("workflow")
    if found:
        check_attrs(program, found.value().copy())
    if program.hasAttribute("version"):
        var version = 0
        try:
            version = parse_int(x_attr(program, "version", ""))
        except:
            fail_static(program, "version must be a positive integer")
        if version < 1:
            fail_static(program, "version must be a positive integer")
    var seen = Dict[String, Int]()
    check_ids(program, seen)
    var nodes = make_nodes(program)
    env.nodes = nodes.copy()
    if len(nodes) > 0:
        var entry = make_entry(program, nodes)
        if entry.byte_length() == 0:
            fail_static(program, "graph needs an entry node")
        for child in program.children():
            var tag = x_tag(child)
            if not is_node_tag(tag):
                fail_static(child, "graph node or statement expected, got <" + tag + ">")
            validate_node(child, POS_DECL, registry, env)
        return
    for child in program.children():
        validate_node(child, POS_STMT, registry, env)


def validate_rules(
    rules: XMLform,
    rule_params: Dict[String, String],
    registry: Registry,
    mut env: CheckCtx,
) raises:
    var seen = Dict[String, Int]()
    check_ids(rules, seen)
    var saved_rule = env.in_rule
    env.in_rule = True
    for rule in rules.children():
        validate_node(rule, POS_DECL, registry, env)
    env.in_rule = saved_rule



def validate_all(program: XMLform, rules: Optional[XMLform], registry: Registry) raises:
    var env = CheckCtx()
    env.invokable = registry.invokable.copy()
    env.allowed_caps = registry.allowed_caps
    if rules:
        var params = collect_rules(rules.value())
        env.rule_params = params.copy()
        validate_rules(rules.value(), params, registry, env)
    validate_program(program, registry, env)
