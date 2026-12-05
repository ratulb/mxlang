# `mxlang::Activation`: one open call. `s0..s2` are integer tag-owned scratch.
struct Activation(Copyable, Movable):
    var op: Int                 # dense op id; must equal bind(unit,node)
    var node: Int               # node id in `unit`
    var unit: Int               # owning unit index
    var cursor: Int             # child index
    var s0: Int
    var s1: Int
    var s2: Int
    var scope: Int              # handle into scope table

    def __init__(out self, op: Int, node: Int, scope: Int = 0, unit: Int = 0):
        self.op = op
        self.node = node
        self.unit = unit
        self.cursor = 0
        self.s0 = 0
        self.s1 = 0
        self.s2 = 0
        self.scope = scope
