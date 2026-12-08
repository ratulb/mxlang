from mxtree import XMLform
from .native_ctx import NativeCtx

trait Invokable:
    comptime NAME: StaticString
    comptime CAPS: StaticString
    comptime IS_EFFECT: Bool

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises: ...


comptime NativeInvokeFn = def(XMLform, XMLform, NativeCtx) raises thin -> None


struct NativeSpec(Copyable, Movable):
    var name: String
    var caps: List[String]
    var is_effect: Bool
    var invoke: NativeInvokeFn

    def __init__(
        out self,
        name: String,
        caps: List[String],
        is_effect: Bool,
        invoke: NativeInvokeFn,
    ):
        self.name = name.copy()
        self.caps = caps.copy()
        self.is_effect = is_effect
        self.invoke = invoke


def native_spec[N: Invokable]() -> NativeSpec:
    from .capability import capability_names
    return NativeSpec(
        String(N.NAME), capability_names(String(N.CAPS)), N.IS_EFFECT, N.invoke
    )


struct InvokableTable(Copyable, Movable, Sized):
    var entries: List[NativeSpec]
    var name_index: List[Int]

    def __init__(out self):
        self.entries = List[NativeSpec]()
        self.name_index = List[Int]()

    def __init__(out self, var entries: List[NativeSpec]) raises:
        self.entries = entries^
        self.name_index = List[Int]()
        self._build_name_index()

    def __init__(out self, spec: NativeSpec) raises:
        self.entries = List[NativeSpec]()
        self.entries.append(spec.copy())
        self.name_index = List[Int]()
        self._build_name_index()

    def _build_name_index(mut self) raises:
        var ids = List[Int]()
        for i in range(len(self.entries)):
            ids.append(i)
        for i in range(1, len(ids)):
            var j = i
            while j > 0 and self.entries[ids[j]].name < self.entries[ids[j - 1]].name:
                var tmp = ids[j]
                ids[j] = ids[j - 1]
                ids[j - 1] = tmp
                j -= 1
        for i in range(1, len(ids)):
            if self.entries[ids[i]].name == self.entries[ids[i - 1]].name:
                raise Error(
                    "invokable: duplicate native name '"
                    + self.entries[ids[i]].name
                    + "'"
                )
        self.name_index = ids^

    def __len__(self) -> Int:
        return len(self.entries)

    def entry(self, id: Int) raises -> NativeSpec:
        if id < 0 or id >= len(self.entries):
            raise Error("invokable: unknown id")
        return self.entries[id].copy()

    def name(self, id: Int) raises -> String:
        return self.entry(id).name.copy()

    def bind(self, name: String) raises -> Int:
        var lo = 0
        var hi = len(self.name_index)
        while lo < hi:
            var mid = (lo + hi) // 2
            var id = self.name_index[mid]
            var current = self.entries[id].name
            if current == name:
                return id
            if current < name:
                lo = mid + 1
            else:
                hi = mid
        raise Error("invokable: unknown name '" + name + "'")

    def caps(self, id: Int) raises -> List[String]:
        return self.entry(id).caps.copy()

    def effect(self, id: Int) raises -> Bool:
        return self.entry(id).is_effect

    def invoke(self, id: Int, input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        if id < 0 or id >= len(self.entries):
            raise Error("invokable: unknown id")
        self.entries[id].invoke(input, output, ctx.copy())
