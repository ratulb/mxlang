# `mxlang::ScopeTable`: kernel-owned lexical scope handles for activations.
#
# Scopes are integer handles (`Activation.scope`). Handle 0 is the global
# scope. Each open scope records its parent; a lookup walks the parent chain.
# Values are `Value`s bound by name (currently `CALL` `<ARG name=...>`).
#
# Bindings are chained per scope (`heads`/`prev`) so a lookup only visits the
# bindings of the scopes on its parent chain, never every binding made by the
# program. `owners`/`names`/`values` stay flat for snapshot encoding; a closed
# scope's entries are marked `-1` and its chain head is dropped.
from .numbers import Value


struct ScopeTable(Movable):
    var parents: List[Int]
    var live: List[Bool]
    var owners: List[Int]
    var names: List[String]
    var values: List[Value]
    var free: List[Int]
    var heads: List[Int]
    var prev: List[Int]

    def __init__(out self):
        self.parents = List[Int]()
        self.parents.append(-1)
        self.live = List[Bool]()
        self.live.append(True)
        self.owners = List[Int]()
        self.names = List[String]()
        self.values = List[Value]()
        self.free = List[Int]()
        self.heads = List[Int]()
        self.heads.append(-1)
        self.prev = List[Int]()

    def open(mut self, parent: Int) -> Int:
        if len(self.free) > 0:
            var handle = self.free.pop()
            self.parents[handle] = parent
            self.live[handle] = True
            self.heads[handle] = -1
            return handle
        var handle = len(self.parents)
        self.parents.append(parent)
        self.live.append(True)
        self.heads.append(-1)
        return handle

    def bind(mut self, handle: Int, name: String, value: Value):
        if handle < 0 or handle >= len(self.parents) or not self.live[handle]:
            return
        self.owners.append(handle)
        self.names.append(name.copy())
        self.values.append(value.copy())
        self.prev.append(self.heads[handle])
        self.heads[handle] = len(self.owners) - 1

    def lookup(self, handle: Int, name: String) -> Optional[Value]:
        var current = handle
        while current >= 0 and current < len(self.parents):
            if self.live[current]:
                var i = self.heads[current]
                while i >= 0:
                    if self.names[i] == name:
                        return Optional[Value](self.values[i].copy())
                    i = self.prev[i]
            current = self.parents[current]
        return Optional[Value]()

    def close(mut self, handle: Int):
        if handle <= 0 or handle >= len(self.parents) or not self.live[handle]:
            return
        self.live[handle] = False
        var i = self.heads[handle]
        while i >= 0:
            self.owners[i] = -1
            i = self.prev[i]
        self.heads[handle] = -1
        self.free.append(handle)
