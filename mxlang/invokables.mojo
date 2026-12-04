from mxtree import XMLform
from .native_ctx import NativeCtx

comptime CAP_PURE = 1
comptime CAP_READ = 2
comptime CAP_WRITE = 4
comptime CAP_EXEC = 8
comptime CAP_NET = 16
comptime CAP_IPC = 32
comptime CAP_ALL = CAP_PURE | CAP_READ | CAP_WRITE | CAP_EXEC | CAP_NET | CAP_IPC


trait Invokable:
    comptime NAME: StaticString
    comptime CAPS: Int
    comptime IS_EFFECT: Bool

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises: ...


struct NoTool(Invokable):
    comptime NAME: StaticString = ""
    comptime CAPS: Int = 0
    comptime IS_EFFECT: Bool = False

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = input
        _ = output
        _ = ctx
        raise Error("invokable: no tool registered")


comptime BindFn = def(String) raises thin -> Int
comptime InvokeFn = def(Int, XMLform, XMLform, NativeCtx) raises thin -> None
comptime CapsFn = def(Int) raises thin -> Int
comptime EffectFn = def(Int) raises thin -> Bool


def caps_allows(required: Int, allowed: Int) -> Bool:
    return (required & allowed) == required


struct InvokablePack[
    A: Invokable = NoTool,
    B: Invokable = NoTool,
    C: Invokable = NoTool,
    D: Invokable = NoTool,
    E: Invokable = NoTool,
    F: Invokable = NoTool,
    G: Invokable = NoTool,
    H: Invokable = NoTool,
    I: Invokable = NoTool,
    J: Invokable = NoTool,
]:
    @staticmethod
    def bind_first(name: String) -> Int:
        if name == String(Self.A.NAME):
            return 0
        if name == String(Self.B.NAME):
            return 1
        if name == String(Self.C.NAME):
            return 2
        if name == String(Self.D.NAME):
            return 3
        return -1

    @staticmethod
    def bind_second(name: String) -> Int:
        if name == String(Self.E.NAME):
            return 4
        if name == String(Self.F.NAME):
            return 5
        if name == String(Self.G.NAME):
            return 6
        if name == String(Self.H.NAME):
            return 7
        return -1

    @staticmethod
    def bind_third(name: String) -> Int:
        if name == String(Self.I.NAME):
            return 8
        if name == String(Self.J.NAME):
            return 9
        return -1

    @staticmethod
    def bind(name: String) raises -> Int:
        if name.byte_length() == 0:
            raise Error("invokable: unknown name '" + name + "'")
        var id = Self.bind_first(name)
        if id >= 0:
            return id
        id = Self.bind_second(name)
        if id >= 0:
            return id
        id = Self.bind_third(name)
        if id >= 0:
            return id
        raise Error("invokable: unknown name '" + name + "'")

    @staticmethod
    def invoke(id: Int, input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        match id:
            case 0:
                Self.A.invoke(input, output, ctx.copy())
            case 1:
                Self.B.invoke(input, output, ctx.copy())
            case 2:
                Self.C.invoke(input, output, ctx.copy())
            case 3:
                Self.D.invoke(input, output, ctx.copy())
            case 4:
                Self.E.invoke(input, output, ctx.copy())
            case 5:
                Self.F.invoke(input, output, ctx.copy())
            case 6:
                Self.G.invoke(input, output, ctx.copy())
            case 7:
                Self.H.invoke(input, output, ctx.copy())
            case 8:
                Self.I.invoke(input, output, ctx.copy())
            case 9:
                Self.J.invoke(input, output, ctx.copy())
            case _:
                raise Error("invokable: unknown id")

    @staticmethod
    def caps(id: Int) raises -> Int:
        match id:
            case 0:
                return Self.A.CAPS
            case 1:
                return Self.B.CAPS
            case 2:
                return Self.C.CAPS
            case 3:
                return Self.D.CAPS
            case 4:
                return Self.E.CAPS
            case 5:
                return Self.F.CAPS
            case 6:
                return Self.G.CAPS
            case 7:
                return Self.H.CAPS
            case 8:
                return Self.I.CAPS
            case 9:
                return Self.J.CAPS
            case _:
                raise Error("invokable: unknown id")

    @staticmethod
    def effect(id: Int) raises -> Bool:
        match id:
            case 0:
                return Self.A.IS_EFFECT
            case 1:
                return Self.B.IS_EFFECT
            case 2:
                return Self.C.IS_EFFECT
            case 3:
                return Self.D.IS_EFFECT
            case 4:
                return Self.E.IS_EFFECT
            case 5:
                return Self.F.IS_EFFECT
            case 6:
                return Self.G.IS_EFFECT
            case 7:
                return Self.H.IS_EFFECT
            case 8:
                return Self.I.IS_EFFECT
            case 9:
                return Self.J.IS_EFFECT
            case _:
                raise Error("invokable: unknown id")


struct InvokableTable(Copyable, Movable):
    var bind: BindFn
    var invoke: InvokeFn
    var caps: CapsFn
    var effect: EffectFn

    def __init__(out self):
        self.bind = InvokablePack[].bind
        self.invoke = InvokablePack[].invoke
        self.caps = InvokablePack[].caps
        self.effect = InvokablePack[].effect

    def __init__(out self, bind: BindFn, invoke: InvokeFn, caps: CapsFn, effect: EffectFn):
        self.bind = bind
        self.invoke = invoke
        self.caps = caps
        self.effect = effect


def invokable_table[
    A: Invokable = NoTool,
    B: Invokable = NoTool,
    C: Invokable = NoTool,
    D: Invokable = NoTool,
    E: Invokable = NoTool,
    F: Invokable = NoTool,
    G: Invokable = NoTool,
    H: Invokable = NoTool,
    I: Invokable = NoTool,
    J: Invokable = NoTool,
]() -> InvokableTable:
    var bind: BindFn = InvokablePack[A, B, C, D, E, F, G, H, I, J].bind
    var invoke: InvokeFn = InvokablePack[A, B, C, D, E, F, G, H, I, J].invoke
    var caps: CapsFn = InvokablePack[A, B, C, D, E, F, G, H, I, J].caps
    var effect: EffectFn = InvokablePack[A, B, C, D, E, F, G, H, I, J].effect
    return InvokableTable(bind, invoke, caps, effect)
