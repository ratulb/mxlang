# `mxlang::NativeCtx`: absolute paths are accepted when they resolve
# inside the root, and rejected with a root-naming error otherwise.
from std.os.path import join, realpath

from mxlang import NativeCtx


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
    var t = Tally()
    var root = realpath(".")
    var ctx = NativeCtx(root.copy())
    var rel = String("mxlang/native_ctx.mojo")
    var abs_inside = join(root.copy(), rel.copy())

    # Relative paths keep working.
    var rel_ok = False
    try:
        rel_ok = ctx.resolve_existing(rel.copy()) == abs_inside
    except e:
        print("  unexpected: " + String(e))
    t.check("relative existing resolves", rel_ok)

    # An absolute path inside the root is accepted as-is.
    var abs_ok = False
    try:
        abs_ok = ctx.resolve_existing(abs_inside.copy()) == abs_inside
    except e:
        print("  unexpected: " + String(e))
    t.check("absolute inside root accepted", abs_ok)

    # `..` components are fine when the canonical path stays inside.
    var dotdot = join(root.copy(), String("mxlang/../mxlang/native_ctx.mojo"))
    var dotdot_ok = False
    try:
        dotdot_ok = ctx.resolve_existing(dotdot.copy()) == abs_inside
    except e:
        print("  unexpected: " + String(e))
    t.check("absolute with .. normalizes inside", dotdot_ok)

    # Outside the root: rejected, and the error names the root.
    var outside_msg = String()
    try:
        _ = ctx.resolve_existing(String("/etc/passwd"))
    except e:
        outside_msg = String(e)
    t.check(
        "absolute outside rejected naming root",
        "outside root" in outside_msg and root in outside_msg,
    )

    # Relative escape is still rejected lexically.
    var escape_denied = False
    try:
        _ = ctx.resolve_existing(String("../etc/passwd"))
    except e:
        escape_denied = "path escape" in String(e)
    t.check("relative .. still denied", escape_denied)

    # Writable: absolute inside resolves; absolute outside is denied.
    var probe = join(root.copy(), String("native_ctx_probe.tmp"))
    var w_ok = False
    try:
        w_ok = ctx.resolve_writable(probe.copy()) == probe
    except e:
        print("  unexpected: " + String(e))
    t.check("writable absolute inside accepted", w_ok)

    var w_denied = False
    try:
        _ = ctx.resolve_writable(String("/etc/passwd"))
    except e:
        w_denied = "sandbox escape" in String(e) or "outside root" in String(e)
    t.check("writable absolute outside denied", w_denied)

    # Exists: absolute inside works; absolute outside is denied.
    var e_ok = False
    var e_out_denied = False
    try:
        e_ok = ctx.exists(abs_inside.copy())
    except e:
        print("  unexpected: " + String(e))
    try:
        _ = ctx.exists(String("/etc/passwd"))
    except e:
        e_out_denied = "outside root" in String(e)
    t.check("exists absolute inside true", e_ok)
    t.check("exists absolute outside denied", e_out_denied)

    print(
        "total " + String(t.passed) + " passed, " + String(t.failed) + " failed"
    )
    if t.failed > 0:
        raise Error("test_native_ctx failed")
