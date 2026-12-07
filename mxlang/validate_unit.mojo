# `mxlang::validate_unit`: run each bound tag's `OpSpec.validate` at load time.
#
# Validation is static: it gets the unit and the node, not a data document.
# Tags that need load facts should read the unit tree through `TagCtx.unit`.
from mxtree import XMLform

from .registry import FrozenRegistry
from .tag_ctx import EvalChildFn, TagCtx
from .unit import Symbol, Unit


def _collect_elements(node: XMLform, mut out: List[XMLform]) raises:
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


def validate_unit(unit: Unit, frozen: FrozenRegistry) raises:
    var nodes = List[XMLform]()
    _collect_elements(unit.tree, nodes)
    var ctx = TagCtx(XMLform("data"))
    ctx.set_code(
        unit.copy(),
        List[EvalChildFn](),
        List[Symbol](),
        frozen.native_table.copy(),
        frozen.allowed_caps,
        frozen.effect_table.copy(),
    )
    for node in nodes:
        var node_id = node.nodeId()
        if node_id < 0 or node_id >= len(unit.binding):
            continue
        var op = unit.binding[node_id]
        if op < 0:
            continue
        frozen.op_table[op].validate(ctx, node)
