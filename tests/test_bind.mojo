# `mxlang::Registry.freeze` dense table + `mxlang::Unit.binding` + `mxlang::bind`.
from mxtree import XMLform
from mxlang import OpSpec, Registry, Unit, bind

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
    print("mxlang freeze + Unit.binding + bind")
    var t = Tally()

    var reg = Registry()
    reg.register_op(OpSpec("<IF>", "", ""))
    reg.register_op(OpSpec("<EQ>", "", ""))
    var frozen = reg.freeze()
    t.check("sorted dense op_table[0]", frozen.op_table[0].tag == "<EQ>")
    t.check("sorted dense op_table[1]", frozen.op_table[1].tag == "<IF>")
    t.check("dense len", len(frozen.op_table) == 2)

    var dup = Registry()
    dup.register_op(OpSpec("<EQ>", "", ""))
    dup.register_op(OpSpec("<EQ>", "", ""))
    var dup_rejected = False
    try:
        _ = dup.freeze()
    except e:
        dup_rejected = String(e).find("duplicate") >= 0
    t.check("duplicate tag hard error", dup_rejected)

    var unit = Unit(XMLform("ROOT"), 0)
    unit.add_binding(0, 1)
    unit.add_binding(2, 0)
    t.check("binding node 0", bind(unit, 0) == 1)
    t.check("binding node 2", bind(unit, 2) == 0)
    t.check("non-op slot -1", unit.binding[1] == -1)

    var nonop_rejected = False
    try:
        _ = bind(unit, 1)
    except e:
        nonop_rejected = True
    t.check("non-op bind rejected", nonop_rejected)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_bind failed")
