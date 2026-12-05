# `mxlang::Directive`: tag-owned step result. No `mxlang::Signal`; no `mxlang::StepResult`.
comptime DIRECTIVE_DONE = 0
comptime DIRECTIVE_PUSH = 1
comptime DIRECTIVE_STAY = 2
comptime DIRECTIVE_YIELD = 3
comptime DIRECTIVE_HALT = 4
comptime DIRECTIVE_RAISE = 5
comptime DIRECTIVE_PASS = 6


struct Directive(Copyable, Movable):
    var code: Int
    var arg: Int

    def __init__(out self, code: Int, arg: Int = 0):
        self.code = code
        self.arg = arg
