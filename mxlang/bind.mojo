# `mxlang::bind`: `op == bind(unit,node)`; callable -> global symbol later.
from .unit import Unit

def bind(unit: Unit, node: Int) raises -> Int:
    if node < 0 or node >= len(unit.binding):
        raise Error("mxlang::bind unknown node id " + String(node))
    var op = unit.binding[node]
    if op < 0:
        raise Error("mxlang::bind non-op node id " + String(node))
    return op
