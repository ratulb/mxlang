# `mxlang::link_unit`: load-time node -> dense op binding.
from mxtree import XMLform

from .common import x_tag
from .registry import FrozenRegistry
from .unit import Unit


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


def link_unit(mut unit: Unit, frozen: FrozenRegistry) raises -> Int:
    var nodes = List[XMLform]()
    _collect_elements(unit.tree, nodes)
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
