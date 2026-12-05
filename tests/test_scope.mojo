# `mxlang::ScopeTable`: parent-chain lookup, close, and handle reuse.
from mxlang import ScopeTable, Value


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


def canon(found: Optional[Value]) raises -> String:
    if not found:
        return ""
    return found.value().canonical()


def main() raises:
    print("mxlang ScopeTable lookup + reuse")
    var t = Tally()
    var scopes = ScopeTable()

    var a = scopes.open(0)
    scopes.bind(a, "x", Value.from_int(1))
    t.check("global parent", a > 0)
    t.check("bind in scope", canon(scopes.lookup(a, "x")) == "1")
    t.check("missing name", not scopes.lookup(a, "nope"))

    var b = scopes.open(a)
    scopes.bind(b, "y", Value.from_int(3))
    t.check("parent via child", canon(scopes.lookup(b, "x")) == "1")
    scopes.bind(b, "x", Value.from_int(2))
    t.check("shadow child", canon(scopes.lookup(b, "x")) == "2")
    t.check("child own", canon(scopes.lookup(b, "y")) == "3")

    scopes.close(b)
    t.check("closed not found", not scopes.lookup(b, "y"))

    var c = scopes.open(a)
    t.check("handle reused", c == b)
    t.check("stale binding gone", not scopes.lookup(c, "y"))
    t.check("parent visible after reuse", canon(scopes.lookup(c, "x")) == "1")
    scopes.bind(c, "z", Value.from_int(4))
    t.check("reused binds", canon(scopes.lookup(c, "z")) == "4")
    t.check("parent intact", canon(scopes.lookup(a, "x")) == "1")

    scopes.close(c)
    scopes.close(a)
    t.check("closed parent", not scopes.lookup(a, "x"))

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_scope failed")
