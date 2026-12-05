# `mxlang::Unit`: one parsed source. `mxlang::Document` is data only.
from mxtree import XMLform

from .common import x_attr, x_tag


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


struct Unit(Movable):
    # Parse once. Own the tree. No `XMLform.copy()`, no `XMLform.clone()`.
    var tree: XMLform
    var kind: String
    var label: Int
    var symbols: List[Symbol]

    def __init__(out self, var tree: XMLform, label: Int = 0) raises:
        self.kind = x_tag(tree).copy()
        self.tree = tree^
        self.label = label
        self.symbols = List[Symbol]()

    def add_symbol(mut self, symbol: Symbol):
        self.symbols.append(symbol^)

    def name(self) raises -> String:
        return x_attr(self.tree, "name", "").copy()

    def node_id(self) -> Int:
        return self.tree.nodeId()
