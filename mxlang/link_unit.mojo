# `mxlang::link_unit`: load-time node -> dense op binding.
from mxtree import XMLform

from .common import collect_elements_preorder, x_tag
from .registry import FrozenRegistry
from .unit import Unit


def link_unit(mut unit: Unit, frozen: FrozenRegistry) raises -> Int:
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
    return bound
