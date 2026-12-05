# `mxlang::Native`: host-provided pure/effectful callable. No `mxlang` I/O.
from .invokables import Invokable, InvokableTable, NoTool, invokable_table

comptime Native = Invokable


def native_table[
    A: Invokable = NoTool,
    B: Invokable = NoTool,
    C: Invokable = NoTool,
    D: Invokable = NoTool,
    E: Invokable = NoTool,
    F: Invokable = NoTool,
    G: Invokable = NoTool,
    H: Invokable = NoTool,
    I: Invokable = NoTool,
    J: Invokable = NoTool,
]() -> InvokableTable:
    return invokable_table[A, B, C, D, E, F, G, H, I, J]()
