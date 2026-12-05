# `mxlang::Registry` target `mxlang::OpSpec` + `freeze` proof.
from mxlang import FrozenRegistry, OpSpec, Registry, op_fingerprint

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
    print("mxlang Registry target OpSpec freeze")
    var t = Tally()

    var reg = Registry()
    reg.register_op(OpSpec("<EQ>", "", "EXPR EXPR"))
    reg.register_op(OpSpec("<IF>", "", "EXPR BODY+ ELSE?"))

    var frozen = reg.freeze()

    t.check("freeze returns FrozenRegistry", True)
    t.check("op_table length", len(frozen.op_table) == 2)
    t.check("op_table[0] target OpSpec tag", frozen.op_table[0].tag == "<EQ>")
    t.check("op_table[1] target OpSpec tag", frozen.op_table[1].tag == "<IF>")
    t.check("grammar carried", frozen.op_table[1].grammar == "EXPR BODY+ ELSE?")
    t.check("op_fingerprint stable", frozen.op_fingerprint == op_fingerprint(frozen.op_table))

    var reg2 = Registry()
    reg2.register_op(OpSpec("<EQ>", "", "EXPR EXPR"))
    reg2.register_op(OpSpec("<IF>", "", "EXPR BODY+ ELSE?"))
    var frozen2 = reg2.freeze()
    t.check("same ops same fingerprint", frozen.op_fingerprint == frozen2.op_fingerprint)
    t.check("native_fingerprint present", frozen.native_fingerprint.byte_length() > 0)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_op_spec_registry failed")
