# `mxlang::CodeView`: one immutable generation of installed code.
#
# A `CodeView` bundles everything the kernel dispatches through: linked units,
# global symbols, the frozen op/native/effect tables, the selected entry, and
# the dense eval table. `CodeHandle` is the shared owner: copying it bumps a
# refcount, so an old generation stays alive until its last user releases it.
from std.memory import ArcPointer

from .registry import FrozenRegistry
from .tag_ctx import EvalChildFn
from .unit import Symbol, Unit


struct CodeView(Movable):
    var units: List[Unit]
    var symbols: List[Symbol]
    var frozen: FrozenRegistry
    var entry_unit: Int
    var entry_node: Int
    var generation: Int
    var eval_ops: List[EvalChildFn]

    def __init__(
        out self,
        var units: List[Unit],
        var symbols: List[Symbol],
        frozen: FrozenRegistry,
        entry_unit: Int,
        entry_node: Int,
        generation: Int,
        var eval_ops: List[EvalChildFn],
    ):
        self.units = units^
        self.symbols = symbols^
        self.frozen = frozen.copy()
        self.entry_unit = entry_unit
        self.entry_node = entry_node
        self.generation = generation
        self.eval_ops = eval_ops^

    def entry(self) -> Tuple[Int, Int]:
        return (self.entry_unit, self.entry_node)


struct CodeHandle(Copyable, Movable):
    var ptr: ArcPointer[CodeView]

    def __init__(out self, var view: CodeView):
        self.ptr = ArcPointer(view^)

    def entry(self) -> Tuple[Int, Int]:
        return (self.ptr[].entry_unit, self.ptr[].entry_node)
