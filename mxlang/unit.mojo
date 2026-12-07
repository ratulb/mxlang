# `mxlang::Unit`: one parsed source. `mxlang::Document` is data only.
from mxtree import XMLform, canonical

from .common import fnv1a, x_attr, x_tag


struct Symbol(Copyable, Movable):
    var name: String
    var kind: String
    var unit: Int
    var node: Int

    def __init__(out self, name: String, kind: String, unit: Int, node: Int):
        self.name = name.copy()
        self.kind = kind.copy()
        self.unit = unit
        self.node = node


struct Unit(Copyable, Movable):
    # `copy()` aliases the arena; `clone()` isolates. Parse once at the boundary.
    var tree: XMLform
    var content_hash: String
    var kind: String
    var label: Int
    var symbols: List[Symbol]
    var binding: List[Int]
    var kind_op: Int

    def __init__(out self, var tree: XMLform, label: Int = 0) raises:
        self.kind = x_tag(tree).copy()
        self.content_hash = fnv1a(canonical(tree))
        self.tree = tree^
        self.label = label
        self.symbols = List[Symbol]()
        self.binding = List[Int]()
        self.kind_op = -1

    def add_symbol(mut self, symbol: Symbol):
        self.symbols.append(symbol.copy())

    def add_binding(mut self, node: Int, op: Int):
        while len(self.binding) <= node:
            self.binding.append(-1)
        self.binding[node] = op

    def set_binding(mut self, binding: List[Int]):
        self.binding = binding.copy()

    def name(self) raises -> String:
        return x_attr(self.tree, "name", "").copy()

    def node_id(self) -> Int:
        return self.tree.nodeId()
