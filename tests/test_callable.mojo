# `mxlang::Callable` named callable + `mxlang::Symbol` proof.
from mxlang import Callable, Symbol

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
    print("mxlang Callable")
    var t = Tally()

    var sym = Symbol("workflow.foo", "workflow", 0, 7)
    var c = Callable(sym)
    t.check("named callable name", c.name == "workflow.foo")
    t.check("kind", c.kind == "workflow")
    t.check("unit", c.unit == 0)
    t.check("node", c.node == 7)

    var round = c.symbol()
    t.check("symbol name roundtrip", round.name == "workflow.foo")
    t.check("symbol kind roundtrip", round.kind == "workflow")
    t.check("symbol unit roundtrip", round.unit == 0)
    t.check("symbol node roundtrip", round.node == 7)

    var c2 = Callable("x", "xrule", 1, 3)
    t.check("direct constructor name", c2.name == "x")
    t.check("direct constructor kind", c2.kind == "xrule")
    t.check("direct constructor unit", c2.unit == 1)
    t.check("direct constructor node", c2.node == 3)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_callable failed")
