# Spike D: a kernel with NO case for control tags. Tags own enter/resume/unwind.
# The kernel loop only knows: an activation stack, directives, and unwinding.

comptime D_DONE = 0      # this activation finished
comptime D_PUSH = 1      # run child node `arg`, then resume me
comptime D_RAISE = 2     # unwind with signal kind `arg`
comptime D_STAY = 3      # (unwind only) handled: continue by resuming me

comptime U_FAULT = 1
comptime U_BREAK = 2

struct Dir(ImplicitlyCopyable):
    var code: Int
    var arg: Int
    def __init__(out self, code: Int, arg: Int = 0):
        self.code = code
        self.arg = arg

struct Act(Copyable):
    var op: Int
    var node: Int
    var cursor: Int
    var s0: Int
    def __init__(out self, op: Int, node: Int):
        self.op = op
        self.node = node
        self.cursor = 0
        self.s0 = 0

struct Prog(Copyable):
    var op: List[Int]
    var arg: List[Int]
    var kids: List[List[Int]]
    def __init__(out self):
        self.op = List[Int]()
        self.arg = List[Int]()
        self.kids = List[List[Int]]()
    def add(mut self, op: Int, arg: Int, kids: List[Int]) -> Int:
        self.op.append(op)
        self.arg.append(arg)
        self.kids.append(kids.copy())
        return len(self.op) - 1

struct Ctx(Copyable):
    var prog: Prog
    var out: List[Int]
    def __init__(out self, var p: Prog):
        self.prog = p^
        self.out = List[Int]()

comptime Enter = def(mut Ctx, mut Act) raises thin -> Dir
comptime Resume = def(mut Ctx, mut Act) raises thin -> Dir
comptime Unwind = def(mut Ctx, mut Act, Int) raises thin -> Dir   # D_STAY = handled, D_DONE = pass on

struct OpSpec(Copyable):
    var name: String
    var enter: Enter
    var resume: Resume
    var unwind: Unwind
    def __init__(out self, name: String, enter: Enter, resume: Resume, unwind: Unwind):
        self.name = name
        self.enter = enter
        self.resume = resume
        self.unwind = unwind

# ---- default (no-op) methods -------------------------------------------
def e_none(mut c: Ctx, mut a: Act) raises -> Dir: return Dir(D_DONE)
def e_run(mut c: Ctx, mut a: Act) raises -> Dir: return Dir(D_STAY)   # "resume me now"
def r_none(mut c: Ctx, mut a: Act) raises -> Dir: return Dir(D_DONE)
def u_pass(mut c: Ctx, mut a: Act, k: Int) raises -> Dir: return Dir(D_RAISE, k)

# ---- SEQ: run children in order -----------------------------------------
def r_seq(mut c: Ctx, mut a: Act) raises -> Dir:
    if a.cursor < len(c.prog.kids[a.node]):
        var child = c.prog.kids[a.node][a.cursor]
        a.cursor += 1
        return Dir(D_PUSH, child)
    return Dir(D_DONE)

# ---- LOOP n: counter lives in the activation, BREAK handled in unwind -----
def r_loop(mut c: Ctx, mut a: Act) raises -> Dir:
    if a.s0 < c.prog.arg[a.node]:
        a.s0 += 1
        return Dir(D_PUSH, c.prog.kids[a.node][0])
    return Dir(D_DONE)
def u_loop(mut c: Ctx, mut a: Act, k: Int) raises -> Dir:
    if k == U_BREAK:
        return Dir(D_DONE)         # handled: the loop itself finishes (see kernel rule below)
    return Dir(D_RAISE, k)         # pass: not mine

# ---- TRY body catch: phase in s0 ---------------------------------------------
def r_try(mut c: Ctx, mut a: Act) raises -> Dir:
    if a.s0 == 0:
        a.s0 = 1
        return Dir(D_PUSH, c.prog.kids[a.node][0])      # body
    return Dir(D_DONE)                                   # body or catch finished
def u_try(mut c: Ctx, mut a: Act, k: Int) raises -> Dir:
    if k == U_FAULT and a.s0 == 1:
        a.s0 = 2
        return Dir(D_PUSH, c.prog.kids[a.node][1])       # run catch
    return Dir(D_RAISE, k)

# ---- simple statements do all their work in enter -----------------------------
def e_emit(mut c: Ctx, mut a: Act) raises -> Dir:
    c.out.append(c.prog.arg[a.node])
    return Dir(D_DONE)
def e_fail(mut c: Ctx, mut a: Act) raises -> Dir: return Dir(D_RAISE, U_FAULT)
def e_break(mut c: Ctx, mut a: Act) raises -> Dir: return Dir(D_RAISE, U_BREAK)

comptime SEQ = 0
comptime LOOP = 1
comptime TRY = 2
comptime EMIT = 3
comptime FAIL = 4
comptime BREAK = 5

def run(mut c: Ctx, table: List[OpSpec], entry: Int) raises -> Int:
    """The whole kernel. Returns 0 ok, 1 uncaught fault."""
    var st = List[Act]()
    var first = Act(c.prog.op[entry], entry)
    var d = table[first.op].enter(c, first)
    st.append(first^)
    var steps = 0
    while len(st) > 0:
        steps += 1
        if steps > 10_000:
            raise Error("fuel")
        if d.code == D_PUSH:
            var child = Act(c.prog.op[d.arg], d.arg)
            d = table[child.op].enter(c, child)
            st.append(child^)
        elif d.code == D_STAY:
            d = table[st[len(st) - 1].op].resume(c, st[len(st) - 1])
        elif d.code == D_DONE:
            _ = st.pop()
            if len(st) == 0:
                break
            d = table[st[len(st) - 1].op].resume(c, st[len(st) - 1])
        elif d.code == D_RAISE:
            var kind = d.arg
            var handled = False
            _ = st.pop()                      # the raiser itself is gone
            while len(st) > 0:
                var u = table[st[len(st) - 1].op].unwind(c, st[len(st) - 1], kind)
                if u.code == D_PUSH:          # handler wants to run something (catch block)
                    d = u
                    handled = True
                    break
                if u.code == D_DONE:          # handled by finishing this activation (loop on BREAK)
                    _ = st.pop()
                    if len(st) > 0:
                        d = table[st[len(st) - 1].op].resume(c, st[len(st) - 1])
                    else:
                        d = Dir(D_DONE)
                    handled = True
                    break
                _ = st.pop()                  # D_RAISE: not handled, keep unwinding
            if not handled:
                return 1
        else:
            raise Error("bad directive")
    return 0

def main() raises:
    var table = List[OpSpec]()
    table.append(OpSpec("SEQ", e_run, r_seq, u_pass))
    table.append(OpSpec("LOOP", e_run, r_loop, u_loop))
    table.append(OpSpec("TRY", e_run, r_try, u_try))
    table.append(OpSpec("EMIT", e_emit, r_none, u_pass))
    table.append(OpSpec("FAIL", e_fail, r_none, u_pass))
    table.append(OpSpec("BREAK", e_break, r_none, u_pass))

    var p = Prog()
    var none = List[Int]()
    def kids(a: Int, b: Int = -1, c: Int = -1, d: Int = -1, e: Int = -1) -> List[Int]:
        var l = List[Int]()
        l.append(a)
        if b >= 0: l.append(b)
        if c >= 0: l.append(c)
        if d >= 0: l.append(d)
        if e >= 0: l.append(e)
        return l^
    var e1 = p.add(EMIT, 1, none)
    var e2 = p.add(EMIT, 2, none)
    var f = p.add(FAIL, 0, none)
    var e3 = p.add(EMIT, 3, none)
    var body = p.add(SEQ, 0, kids(e2, f, e3))
    var e4 = p.add(EMIT, 4, none)
    var tr = p.add(TRY, 0, kids(body, e4))
    var e5 = p.add(EMIT, 5, none)
    var br = p.add(BREAK, 0, none)
    var lb = p.add(SEQ, 0, kids(e5, br))
    var lp1 = p.add(LOOP, 5, kids(lb))
    var e6 = p.add(EMIT, 6, none)
    var lp2 = p.add(LOOP, 3, kids(e6))
    var e7 = p.add(EMIT, 7, none)
    var root = p.add(SEQ, 0, kids(e1, tr, lp1, lp2, e7))
    # BREAK crossing a TRY inside a loop
    var e8 = p.add(EMIT, 8, none)
    var br2 = p.add(BREAK, 0, none)
    var tb = p.add(SEQ, 0, kids(e8, br2))
    var tr2 = p.add(TRY, 0, kids(tb, e4))
    var e9 = p.add(EMIT, 9, none)
    var lb2 = p.add(SEQ, 0, kids(tr2, e9))
    var lp3 = p.add(LOOP, 4, kids(lb2))
    var root2 = p.add(SEQ, 0, kids(lp3, e7))
    # uncaught fault
    var f2 = p.add(FAIL, 0, none)
    var root3 = p.add(SEQ, 0, kids(e1, f2, e7))

    var c = Ctx(p^)
    var rc = run(c, table, root)
    print("prog1 rc", rc, "out", "")
    for x in c.out: print(x, end=" ")
    print()
    c.out = List[Int]()
    rc = run(c, table, root2)
    print("prog2 (BREAK through TRY) rc", rc)
    for x in c.out: print(x, end=" ")
    print()
    c.out = List[Int]()
    rc = run(c, table, root3)
    print("prog3 (uncaught FAIL) rc", rc)
    for x in c.out: print(x, end=" ")
    print()
