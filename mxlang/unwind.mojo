# `mxlang::UnwindStack`: kernel-owned in-flight control/fault.
from .fault import Fault
from .numbers import Value

comptime UNWIND_RETURN = 0
comptime UNWIND_BREAK = 1
comptime UNWIND_CONTINUE = 2
comptime UNWIND_FAULT = 3


struct UnwindState(Movable):
    var kind: Int
    var fault: Fault
    var value: Value

    def __init__(out self, kind: Int, var fault: Fault, value: Value = Value()):
        self.kind = kind
        self.fault = fault^
        self.value = value.copy()


struct UnwindStack(Movable):
    var states: List[UnwindState]

    def __init__(out self):
        self.states = List[UnwindState]()

    def push(mut self, var state: UnwindState):
        self.states.append(state^)

    def pop(mut self) raises -> UnwindState:
        return self.states.pop()

    def len(self) -> Int:
        return len(self.states)

    def refresh(mut self, kind: Int, fault: Fault):
        self.states[len(self.states) - 1] = UnwindState(kind, fault.copy())
