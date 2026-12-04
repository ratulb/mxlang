from mxtree import XMLform
from .common import (
    FR_BLOCK,
    FR_CALL,
    FR_FOREACH,
    FR_FOR,
    FR_GRAPH,
    FR_WHILE,
    FR_TRY,
    FR_CATCH,
    FR_FINALLY,
    NONE,
    SIG_BREAK,
    SIG_CALL,
    SIG_CONTINUE,
    SIG_ENTER,
    SIG_FOREACH,
    SIG_FOR,
    SIG_HALT,
    SIG_NEXT,
    SIG_RETURN,
    SIG_TRANSITION,
    SIG_TRY,
    SIG_WHILE,
    DOC_PROGRAM,
    fail,
)


comptime CTL_NONE = 0
comptime CTL_POP = 1
comptime CTL_GRAPH_FINISH = 2
comptime CTL_LOOP_AGAIN = 3
comptime CTL_LOOP_EXIT = 4
comptime CTL_RETURN = 5
comptime CTL_BREAK = 6
comptime CTL_CONTINUE = 7
comptime CTL_HALT = 8
comptime CTL_GOTO = 9
comptime CTL_PUSH_BLOCK = 10
comptime CTL_PUSH_LOOP = 11
comptime CTL_PUSH_CALL = 12
comptime CTL_SUSPEND = 13
comptime CTL_PUSH_TRY = 14


struct Frame(Copyable, Movable):
    var kind: Int
    var doc: Int
    var block_id: Int
    var owner_id: Int
    var cursor: Int
    var counter: Int
    var end: Int
    var var_name: String
    var local_data: Optional[XMLform]
    var caller_data: Optional[XMLform]
    var input_doc: Optional[XMLform]
    var message_doc: Optional[XMLform]
    var caller_input: Optional[XMLform]
    var caller_message: Optional[XMLform]
    var output_doc: XMLform
    var result_written: Bool
    var scope_id: Int
    var into_path: String
    var node_name: String
    var target: String

    def __init__(
        out self,
        kind: Int,
        doc: Int,
        block_id: Int,
        owner_id: Int,
        cursor: Int,
    ) raises:
        self.kind = kind
        self.doc = doc
        self.block_id = block_id
        self.owner_id = owner_id
        self.cursor = cursor
        self.counter = 0
        self.end = 0
        self.var_name = String("")
        self.local_data = Optional[XMLform]()
        self.caller_data = Optional[XMLform]()
        self.input_doc = Optional[XMLform]()
        self.message_doc = Optional[XMLform]()
        self.caller_input = Optional[XMLform]()
        self.caller_message = Optional[XMLform]()
        self.output_doc = XMLform("out")
        self.result_written = False
        self.scope_id = 0
        self.into_path = String("")
        self.node_name = String("")
        self.target = String("")


struct FrameRule(Movable):
    var exhausted: Int
    var catches: List[Int]
    var on_catch: List[Int]

    def __init__(out self, exhausted: Int):
        self.exhausted = exhausted
        self.catches = List[Int]()
        self.on_catch = List[Int]()

    def catch_action(self, ctl: Int) -> Int:
        for i in range(len(self.catches)):
            if self.catches[i] == ctl:
                return self.on_catch[i]
        return CTL_NONE


def frame_rule(kind: Int) raises -> FrameRule:
    if kind == FR_BLOCK:
        return FrameRule(CTL_POP)
    if kind == FR_GRAPH:
        return FrameRule(CTL_GRAPH_FINISH)
    if kind == FR_WHILE or kind == FR_FOR or kind == FR_FOREACH:
        var rule = FrameRule(CTL_LOOP_AGAIN)
        rule.catches.append(CTL_BREAK)
        rule.on_catch.append(CTL_LOOP_EXIT)
        rule.catches.append(CTL_CONTINUE)
        rule.on_catch.append(CTL_LOOP_AGAIN)
        return rule^
    if kind == FR_TRY or kind == FR_CATCH or kind == FR_FINALLY:
        return FrameRule(CTL_POP)
    if kind == FR_CALL:
        var rule = FrameRule(CTL_RETURN)
        rule.catches.append(CTL_RETURN)
        rule.on_catch.append(CTL_RETURN)
        return rule^
    fail("state", "bad frame kind", Optional[XMLform](), -1)
    return FrameRule(CTL_NONE)


def control_kind(sig_kind: Int) -> Int:
    if sig_kind == SIG_NEXT:
        return CTL_NONE
    if sig_kind == SIG_ENTER:
        return CTL_PUSH_BLOCK
    if sig_kind == SIG_WHILE or sig_kind == SIG_FOR or sig_kind == SIG_FOREACH:
        return CTL_PUSH_LOOP
    if sig_kind == SIG_CALL:
        return CTL_PUSH_CALL
    if sig_kind == SIG_TRY:
        return CTL_PUSH_TRY
    if sig_kind == SIG_HALT:
        return CTL_HALT
    if sig_kind == SIG_BREAK:
        return CTL_BREAK
    if sig_kind == SIG_CONTINUE:
        return CTL_CONTINUE
    if sig_kind == SIG_RETURN:
        return CTL_RETURN
    if sig_kind == SIG_TRANSITION:
        return CTL_GOTO
    return CTL_SUSPEND
