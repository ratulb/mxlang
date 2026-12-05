# Spike A: provider registration. (1) plain functions def(mut Registry) raises; (2) trait pack with comptime for.
comptime Handler = def(mut Ctx) raises thin -> Int

struct Ctx(Copyable):
    var n: Int
    def __init__(out self):
        self.n = 0

struct Row(Copyable):
    var tag: String
    var h: Handler
    def __init__(out self, tag: String, h: Handler):
        self.tag = tag
        self.h = h

struct Registry(Copyable):
    var rows: List[Row]
    def __init__(out self):
        self.rows = List[Row]()
    def add(mut self, tag: String, h: Handler) raises:
        for r in self.rows:
            if r.tag == tag:
                raise Error("duplicate tag: " + tag)
        self.rows.append(Row(tag, h))

def h_a(mut c: Ctx) raises -> Int:
    c.n += 1
    return 1

def h_b(mut c: Ctx) raises -> Int:
    c.n += 10
    return 2

# (1) a provider is just a function
def std_tags(mut r: Registry) raises:
    r.add("A", h_a)

def db_tags(mut r: Registry) raises:
    r.add("B", h_b)

def merge(providers: List[def(mut Registry) raises thin]) raises -> Registry:
    var r = Registry()
    for i in range(len(providers)):
        providers[i](r)
    return r^

# (2) provider as a trait, merged by a variadic pack
trait Provider:
    @staticmethod
    def register(mut r: Registry) raises: ...

struct StdP(Provider):
    @staticmethod
    def register(mut r: Registry) raises:
        r.add("A", h_a)

struct DbP(Provider):
    @staticmethod
    def register(mut r: Registry) raises:
        r.add("B", h_b)

def merge_pack[*Ps: Provider]() raises -> Registry:
    var r = Registry()
    comptime for i in range(len(Ps)):
        Ps[i].register(r)
    return r^

def main() raises:
    var ps = List[def(mut Registry) raises thin]()
    ps.append(std_tags)
    ps.append(db_tags)
    var r = merge(ps)
    var c = Ctx()
    for row in r.rows:
        _ = row.h(c)
    print("fn-list merge:", len(r.rows), "rows, n =", c.n)
    ps.append(db_tags)
    try:
        _ = merge(ps)
    except e:
        print("duplicate caught:", e)
    var r2 = merge_pack[StdP, DbP]()
    print("trait-pack merge:", len(r2.rows))
