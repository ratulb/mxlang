# `mxlang::Program.symbols` + `mxlang::Program.entry` + `mxlang::link_check`.
from mxtree import XMLform
from mxlang import Callable, Program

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
    print("mxlang Program.symbols + Program.entry")
    var t = Tally()

    var p = Program(XMLform("workflow"))
    t.check("Program.entry exists", p.entry.byte_length() >= 0)
    t.check("symbols initially empty", len(p.symbols) == 0)

    p.add_symbol(Callable("a", "workflow", 0, 0))
    t.check("symbols added", len(p.symbols) == 1)
    t.check("callable name", p.symbols[0].name == "a")
    p.link_check()
    t.check("Program.link_check ok", True)

    var dup_rejected = False
    try:
        p.add_symbol(Callable("a", "xrule", 0, 1))
    except e:
        dup_rejected = String(e).find("duplicate global") >= 0
    t.check("duplicate global rejected", dup_rejected)
    t.check("failed add not committed", len(p.symbols) == 1)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_program_symbols failed")
