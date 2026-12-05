# `mxlang::link_check` proof.
from mxlang import Callable, link_check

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
    print("mxlang link_check")
    var t = Tally()

    var good = List[Callable]()
    good.append(Callable("a", "workflow", 0, 0))
    good.append(Callable("b", "xrule", 0, 1))
    link_check(good)
    t.check("distinct callables ok", True)

    var dup = List[Callable]()
    dup.append(Callable("a", "workflow", 0, 0))
    dup.append(Callable("a", "xrule", 1, 0))
    var dup_rejected = False
    try:
        link_check(dup)
    except e:
        dup_rejected = String(e).find("duplicate global") >= 0
    t.check("duplicate global hard error", dup_rejected)

    var missing = List[Callable]()
    missing.append(Callable("a", "workflow", 0, -1))
    var missing_rejected = False
    try:
        link_check(missing)
    except e:
        missing_rejected = String(e).find("target missing") >= 0
    t.check("target missing hard error", missing_rejected)

    var empty_name = List[Callable]()
    empty_name.append(Callable("", "workflow", 0, 0))
    var empty_rejected = False
    try:
        link_check(empty_name)
    except e:
        empty_rejected = True
    t.check("empty name rejected", empty_rejected)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_link_check failed")
