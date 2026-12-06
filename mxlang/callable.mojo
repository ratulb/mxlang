# `mxlang::Callable`: named callable. `mxlang::Symbol` = resolved name.
from .unit import Symbol


comptime CALL_ENTRY_SLOT = "__call_entry__"

struct Callable(Copyable, Movable):
    var name: String
    var kind: String
    var unit: Int
    var node: Int

    def __init__(out self, name: String, kind: String, unit: Int, node: Int):
        self.name = name.copy()
        self.kind = kind.copy()
        self.unit = unit
        self.node = node

    def __init__(out self, symbol: Symbol):
        self.name = symbol.name.copy()
        self.kind = symbol.kind.copy()
        self.unit = symbol.unit
        self.node = symbol.node

    def symbol(self) -> Symbol:
        return Symbol(self.name.copy(), self.kind.copy(), self.unit, self.node)
