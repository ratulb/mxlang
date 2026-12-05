from std.sys import size_of
from std.memory import ArcPointer
from std.time import monotonic

struct Fat(Copyable):
    # shaped like today's Frame: 20 fields, Strings + shared handles + ints
    var kind: Int
    var doc: ArcPointer[List[Int]]
    var block_id: Int
    var owner_id: Int
    var cursor: Int
    var counter: Int
    var end: Int
    var var_name: String
    var local_data: ArcPointer[List[Int]]
    var caller_data: ArcPointer[List[Int]]
    var input_doc: ArcPointer[List[Int]]
    var message_doc: ArcPointer[List[Int]]
    var caller_input: ArcPointer[List[Int]]
    var caller_message: ArcPointer[List[Int]]
    var output_doc: ArcPointer[List[Int]]
    var result_written: Bool
    var scope_id: Int
    var into_path: String
    var node_name: String
    var target: String
    def __init__(out self, shared: ArcPointer[List[Int]], i: Int):
        self.kind = i
        self.doc = shared
        self.block_id = i
        self.owner_id = 0
        self.cursor = 0
        self.counter = 0
        self.end = 0
        self.var_name = "loop_variable"
        self.local_data = shared
        self.caller_data = shared
        self.input_doc = shared
        self.message_doc = shared
        self.caller_input = shared
        self.caller_message = shared
        self.output_doc = shared
        self.result_written = False
        self.scope_id = 0
        self.into_path = "result/value"
        self.node_name = "approval_step"
        self.target = "next_task"

struct Thin(Copyable):
    # tag-owned activation: dense op id + node + cursor + 3 generic slots + scope id
    var op: Int
    var node: Int
    var cursor: Int
    var s0: Int
    var s1: Int
    var s2: Int
    var scope: Int
    def __init__(out self, i: Int):
        self.op = i
        self.node = i
        self.cursor = 0
        self.s0 = 0
        self.s1 = 0
        self.s2 = 0
        self.scope = 0

def main() raises:
    comptime N = 3_000_000
    var shared = ArcPointer(List[Int]())
    var sink = 0
    # a call-heavy shape: push 3 frames deep, pop 3, N times
    var t0 = monotonic()
    var fat = List[Fat]()
    for i in range(N):
        for d in range(3):
            fat.append(Fat(shared, i + d))
        for d in range(3):
            var f = fat.pop()
            sink += f.kind + f.cursor
    var t1 = monotonic()
    var thin = List[Thin]()
    for i in range(N):
        for d in range(3):
            thin.append(Thin(i + d))
        for d in range(3):
            var f = thin.pop()
            sink += f.op + f.cursor
    var t2 = monotonic()
    print("fat  (20 fields, Strings + Arc): ", (t1 - t0) // 1_000_000, "ms for", N * 3, "push+pop")
    print("thin (7 Ints):                    ", (t2 - t1) // 1_000_000, "ms")
    print("sizeof Fat/Thin:", size_of[Fat](), size_of[Thin](), "sink", sink)
