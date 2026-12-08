# `mxlang::validate_unit`: run each bound tag's `OpSpec.validate` at load time.
#
# Validation is static: it gets the unit and the node, not a data document.
# Tags that need load facts read the unit tree through `TagCtx.unit`; tags that
# need structural context (e.g. "inside a loop") read `TagCtx.ancestors`, which
# the kernel maintains generically while it walks the tree.
from mxtree import XMLform

from .common import collect_elements_preorder, x_tag
from .registry import FrozenRegistry
from .tag_ctx import EvalChildFn, TagCtx
from .unit import Symbol, Unit


def _validate_subtree(
    mut ctx: TagCtx, frozen: FrozenRegistry, binding: List[Int], node: XMLform
) raises:
    var node_id = node.nodeId()
    if node_id >= 0 and node_id < len(binding):
        var op = binding[node_id]
        if op >= 0:
            frozen.op_table[op].validate(ctx, node)
    ctx.ancestors.append(x_tag(node))
    for child in node.children():
        _validate_subtree(ctx, frozen, binding, child)
    _ = ctx.ancestors.pop()


def link_and_validate(mut unit: Unit, frozen: FrozenRegistry) raises -> Int:
    var nodes = List[XMLform]()
    collect_elements_preorder(unit.tree, nodes)
    var binding = List[Int]()
    var bound = 0
    for node in nodes:
        var node_id = node.nodeId()
        while len(binding) <= node_id:
            binding.append(-1)
        var op = frozen.op_id(x_tag(node))
        if op >= 0:
            binding[node_id] = op
            bound += 1
    unit.set_binding(binding)
    var ctx = TagCtx(XMLform("data"))
    ctx.set_code(
        unit.copy(),
        List[EvalChildFn](),
        List[Symbol](),
        frozen.native_table.copy(),
        frozen.allowed_caps,
        frozen.effect_table.copy(),
    )
    _validate_subtree(ctx, frozen, unit.binding, unit.tree)
    return bound


def validate_unit(unit: Unit, frozen: FrozenRegistry) raises:
    var ctx = TagCtx(XMLform("data"))
    ctx.set_code(
        unit.copy(),
        List[EvalChildFn](),
        List[Symbol](),
        frozen.native_table.copy(),
        frozen.allowed_caps,
        frozen.effect_table.copy(),
    )
    _validate_subtree(ctx, frozen, unit.binding, unit.tree)
