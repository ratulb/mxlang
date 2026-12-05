# `mxlang::link_unit`: node -> dense op binding from a frozen op table.
from mxtree import XMLform

from mxlang import (
    OpSpec,
    Registry,
    Unit,
    bind,
    link_unit,
    x_child,
)


struct Tally:
    var passed: Int
    var failed: Int

    def __init__(out self):
        self.passed = 0
        self.failed = 0

    def check(mut self, name: String, cond: Bool):
        if cond:
            self.passed += 1
            print("  ok    " + name)
        else:
            self.failed += 1
            print("  FAIL  " + name)


def main() raises:
    print("mxlang link_unit node -> dense op binding")
    var t = Tally()

    var reg = Registry()
    reg.register_op(OpSpec("SET", "", "E"))
    reg.register_op(OpSpec("EQ", "", "E E"))
    var frozen = reg.freeze()

    t.check("frozen tag lookup SET", frozen.op_id("SET") == 1)
    t.check("frozen tag lookup EQ", frozen.op_id("EQ") == 0)
    t.check("unknown tag lookup", frozen.op_id("NOPE") == -1)

    var unit = Unit(XMLform.parse("<SET><EQ><NUM>1</NUM><NUM>1</NUM></EQ></SET>"))
    var bound = link_unit(unit, frozen)
    t.check("bound target nodes", bound == 2)

    var root = unit.tree
    var eq = x_child(root, 0)
    var num = x_child(eq, 0)
    t.check("root binds SET", bind(unit, root.nodeId()) == 1)
    t.check("child binds EQ", bind(unit, eq.nodeId()) == 0)
    t.check("unknown NUM stays unbound", unit.binding[num.nodeId()] == -1)

    var rejected = False
    try:
        _ = bind(unit, num.nodeId())
    except e:
        rejected = String(e).find("non-op") >= 0
    t.check("bind rejects unbound node", rejected)

    var before = unit.binding.copy()
    var rebound = link_unit(unit, frozen)
    t.check("relink is idempotent", rebound == 2 and unit.binding == before)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_link_unit failed")
