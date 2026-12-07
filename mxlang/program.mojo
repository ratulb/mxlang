# `mxlang::Program` v1: target `Program.units` + symbols + entry loader.
#
# Transitional name: the legacy `mxlang::Program` (Doc/rules/nodes/binding) still
# drives the legacy `Machine`. This loader is the target shape: a list of
# `Unit`s, each linked against one frozen target op/effect table, plus
# `Unit.symbols` collected into `Program.symbols` and a selected entry
# `(unit, node)`. When the legacy engine is retired this becomes `Program`.
from mxtree import XMLform

from .bind import bind
from .callable import Callable
from .common import fnv1a, x_attr
from .link_check import link_check
from .invokables import InvokableTable
from .link_unit import link_unit
from .op_spec import OpSpec
from .registry import FrozenRegistry
from .unit import Unit
from .validate_unit import validate_unit


def _append_unique(mut symbols: List[Callable], symbol: Callable):
    for i in range(len(symbols)):
        var existing = symbols[i].copy()
        if (
            existing.name == symbol.name
            and existing.unit == symbol.unit
            and existing.node == symbol.node
        ):
            return
    symbols.append(symbol.copy())


struct Program(Movable):
    # Builder until installed: `set_entry`/`add_symbol` mutate a program that no
    # Machine owns yet. `Machine` consumes the program and installs an immutable
    # `CodeView`, so a running machine never observes later mutation.
    var units: List[Unit]
    var symbols: List[Callable]
    var entry_unit: Int
    var entry_node: Int
    var frozen: FrozenRegistry
    var generation: Int
    var content_hash: String

    def __init__(
        out self,
        var sources: List[XMLform],
        frozen: FrozenRegistry,
        generation: Int = 0,
    ) raises:
        if len(sources) == 0:
            raise Error("mxlang::Program requires at least one unit")
        self.frozen = frozen.copy()
        self.units = List[Unit]()
        self.symbols = List[Callable]()
        self.entry_unit = 0
        self.entry_node = -1
        self.generation = generation
        self.content_hash = String("")
        for i in range(len(sources)):
            var unit = Unit(sources[i].copy(), i)
            _ = link_unit(unit, self.frozen)
            validate_unit(unit, self.frozen)
            unit.kind_op = self.frozen.op_id(unit.kind)
            var name = x_attr(unit.tree, "name", "")
            if i != 0 and name.byte_length() > 0:
                var symbol = Callable(name, unit.kind, i, unit.tree.nodeId())
                unit.add_symbol(symbol.symbol())
                _append_unique(self.symbols, symbol)
            for j in range(len(self.frozen.symbol_sources)):
                var extra = self.frozen.symbol_sources[j](unit.copy(), i)
                for k in range(len(extra)):
                    unit.add_symbol(extra[k].copy())
                    _append_unique(self.symbols, Callable(extra[k]))
            self.units.append(unit^)
        self.entry_unit = 0
        self.entry_node = self.units[0].tree.nodeId()
        link_check(self.symbols)
        self._refresh_content_hash()

    def _compute_content_hash(self) -> String:
        var s = String("")
        for i in range(len(self.units)):
            s += self.units[i].content_hash + "\x1e"
        s += (
            self.frozen.op_fingerprint
            + "\x1f"
            + self.frozen.native_fingerprint
            + "\x1f"
            + self.frozen.effect_fingerprint
            + "\x1f"
            + String(self.entry_unit)
            + "\x1f"
            + String(self.entry_node)
        )
        for i in range(len(self.symbols)):
            s += (
                "\x1e"
                + self.symbols[i].name
                + "\x1f"
                + self.symbols[i].kind
                + "\x1f"
                + String(self.symbols[i].unit)
                + "\x1f"
                + String(self.symbols[i].node)
            )
        return fnv1a(s)

    def _refresh_content_hash(mut self):
        self.content_hash = self._compute_content_hash()

    def op_table(self) -> List[OpSpec]:
        return self.frozen.op_table.copy()

    def native_table(self) -> InvokableTable:
        return self.frozen.native_table.copy()

    def op_fingerprint(self) -> String:
        return self.frozen.op_fingerprint.copy()

    def native_fingerprint(self) -> String:
        return self.frozen.native_fingerprint.copy()

    def effect_fingerprint(self) -> String:
        return self.frozen.effect_fingerprint.copy()

    def entry(self) -> Tuple[Int, Int]:
        return (self.entry_unit, self.entry_node)

    def set_entry(mut self, unit: Int, node: Int) raises:
        if unit < 0 or unit >= len(self.units):
            raise Error("mxlang::Program bad entry unit " + String(unit))
        _ = bind(self.units[unit], node)
        self.entry_unit = unit
        self.entry_node = node
        self._refresh_content_hash()

    def add_symbol(mut self, callable: Callable) raises:
        var candidate = self.symbols.copy()
        candidate.append(callable.copy())
        link_check(candidate)
        self.symbols = candidate.copy()
        self._refresh_content_hash()

    def link_check(self) raises:
        link_check(self.symbols)
