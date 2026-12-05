# `mxlang::TagCtx`: kernel-provided context for tag-owned methods.
# Tags never reach into `Machine`; they use this context for evaluation,
# path access, fuel/step facts, and the current scope handle.

from mxtree import XMLform

from .numbers import Value


comptime EvalChildFn = def(mut TagCtx, XMLform) raises thin -> Value
comptime ReadPathFn = def(mut TagCtx, String) raises thin -> Optional[XMLform]
comptime WritePathFn = def(mut TagCtx, String, XMLform) raises thin -> None


def noop_eval_child(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    _ = node
    return Value()


def noop_read_path(mut ctx: TagCtx, path: String) raises -> Optional[XMLform]:
    _ = ctx
    _ = path
    return Optional[XMLform]()


def noop_write_path(mut ctx: TagCtx, path: String, tree: XMLform) raises:
    _ = ctx
    _ = path
    _ = tree


struct TagCtx(Movable):
    var scope: Int
    var steps: Int
    var fuel: Int
    var data: XMLform
    var input: XMLform
    var message: XMLform
    var eval_child: EvalChildFn
    var read_path: ReadPathFn
    var write_path: WritePathFn

    def __init__(
        out self,
        var data: XMLform,
        eval_child: EvalChildFn = noop_eval_child,
        read_path: ReadPathFn = noop_read_path,
        write_path: WritePathFn = noop_write_path,
        scope: Int = 0,
        steps: Int = 0,
        fuel: Int = 0,
    ) raises:
        self.scope = scope
        self.steps = steps
        self.fuel = fuel
        self.data = data^
        self.input = XMLform("in")
        self.message = XMLform("msg")
        self.eval_child = eval_child
        self.read_path = read_path
        self.write_path = write_path

    def eval(mut self, node: XMLform) raises -> Value:
        return self.eval_child(self, node)

    def eval_bool(mut self, node: XMLform) raises -> Bool:
        return self.eval(node).as_bool()

    def eval_int(mut self, node: XMLform) raises -> Int:
        return self.eval(node).as_int()

    def read(mut self, path: String) raises -> Optional[XMLform]:
        return self.read_path(self, path)

    def write(mut self, path: String, tree: XMLform) raises:
        self.write_path(self, path, tree)
