from mxtree import XMLform
from .common import DOC_PROGRAM, DOC_RULES, POS_EXPR, POS_STMT, x_attr
from .edit import nodes_in_order, stable_key
from .registry import Registry


struct Binding(Movable):
    var doc: Int
    var stmt_ops: Dict[Int, Int]
    var expr_ops: Dict[Int, Int]
    var node_keys: Dict[Int, String]

    def __init__(out self, doc: Int):
        self.doc = doc
        self.stmt_ops = Dict[Int, Int]()
        self.expr_ops = Dict[Int, Int]()
        self.node_keys = Dict[Int, String]()


def make_binding(tree: XMLform, index: Int, registry: Registry) raises -> Binding:
    var out = Binding(index)
    for spec in registry.specs:
        var id = tree.lookupName(spec.tag)
        if id < 0:
            continue
        if spec.pos == POS_STMT:
            out.stmt_ops[id] = spec.op
        elif spec.pos == POS_EXPR:
            out.expr_ops[id] = spec.op
    for node in nodes_in_order(tree):
        out.node_keys[node.nodeId()] = stable_key(node)
    return out^


def make_rule_defs(rules: Optional[XMLform]) raises -> Dict[String, XMLform]:
    var out = Dict[String, XMLform]()
    if rules:
        for rule in rules.value().children():
            out[x_attr(rule, "name", "")] = rule.copy()
    return out^
