# `mxlang::TagCtx` + context-aware `mxlang::OpSpec` method proof.
from mxtree import XMLform

from mxlang import (
    DIRECTIVE_DONE,
    DIRECTIVE_PASS,
    DIRECTIVE_PUSH,
    DIRECTIVE_STAY,
    Activation,
    Directive,
    OpSpec,
    TagCtx,
    Value,
    x_child,
    x_tag,
    x_text,
)


struct Tally:
    var passed: Int
    var failed: Int

    def __init__(out self):
        self.passed = 0
        self.failed = 0

    def check(mut self, name: String, cond: Bool):
        if cond:
            self.passed += 1
            print("  ok    " + name)
        else:
            self.failed += 1
            print("  FAIL  " + name)


def eval_fixture(mut ctx: TagCtx, node: XMLform) raises -> Value:
    ctx.steps += 1
    return Value.from_int(Int(x_text(node)))


def read_fixture(mut ctx: TagCtx, path: String) raises -> Optional[XMLform]:
    ctx.steps += 1
    if path == "data":
        return Optional[XMLform](ctx.data.copy())
    return Optional[XMLform]()


def write_fixture(mut ctx: TagCtx, path: String, tree: XMLform) raises:
    ctx.steps += 1
    _ = path
    _ = tree


def tag_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx
    if x_tag(node) != "DOUBLE":
        raise Error("unexpected tag")


def tag_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    var value = ctx.eval_int(x_child(node, 0))
    return Value.from_int(value * 2)


def tag_exec(mut ctx: TagCtx, mut act: Activation, node: XMLform) raises -> Directive:
    _ = node
    ctx.steps += 10
    act.s0 = 7
    return Directive(DIRECTIVE_PUSH, 3)


def tag_enter(mut ctx: TagCtx, mut act: Activation, node: XMLform) raises -> Directive:
    _ = ctx
    _ = node
    act.s1 = 1
    return Directive(DIRECTIVE_STAY)


def tag_resume(mut ctx: TagCtx, mut act: Activation, node: XMLform) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    return Directive(DIRECTIVE_DONE)


def tag_unwind(
    mut ctx: TagCtx, mut act: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = ctx
    _ = act
    _ = node
    if kind == 1:
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PASS)


def main() raises:
    print("mxlang TagCtx + OpSpec method context")
    var t = Tally()

    var ctx = TagCtx(
        XMLform.parse("<data><x>1</x></data>"),
        eval_child=eval_fixture,
        read_path=read_fixture,
        write_path=write_fixture,
        steps=0,
        fuel=100,
    )
    var spec = OpSpec(
        "<DOUBLE>",
        "expr",
        "EXPR",
        validate=tag_validate,
        eval=tag_eval,
        exec=tag_exec,
        enter=tag_enter,
        resume=tag_resume,
        unwind=tag_unwind,
    )
    var node = XMLform.parse("<DOUBLE><TEXT>7</TEXT></DOUBLE>")
    var act = Activation(0, node.nodeId())

    t.check("spec fields carried", spec.tag == "<DOUBLE>")
    t.check("spec attrs carried", spec.attrs == "expr")
    t.check("spec grammar carried", spec.grammar == "EXPR")

    spec.validate(ctx, node)
    t.check("validate gets ctx", ctx.fuel == 100)

    var value = spec.eval(ctx, node)
    t.check("eval uses ctx.eval_int", value.as_int() == 14)
    t.check("eval callback sees ctx", ctx.steps == 1)

    var exec_dir = spec.exec(ctx, act, node)
    t.check("exec returns directive", exec_dir.code == DIRECTIVE_PUSH)
    t.check("exec directive arg", exec_dir.arg == 3)
    t.check("exec mutates activation", act.s0 == 7)
    t.check("exec mutates ctx", ctx.steps == 11)

    var enter_dir = spec.enter(ctx, act, node)
    t.check("enter returns directive", enter_dir.code == DIRECTIVE_STAY)
    t.check("enter mutates activation", act.s1 == 1)

    var resume_dir = spec.resume(ctx, act, node)
    t.check("resume returns directive", resume_dir.code == DIRECTIVE_DONE)

    var handled = spec.unwind(ctx, act, node, 1)
    var passed = spec.unwind(ctx, act, node, 2)
    t.check("unwind handles kind", handled.code == DIRECTIVE_DONE)
    t.check("unwind passes kind", passed.code == DIRECTIVE_PASS)

    var found = ctx.read("data")
    var has_found = False
    if found:
        has_found = True
    t.check("read callback", has_found)
    ctx.write("data", node)
    t.check("write callback sees ctx", ctx.steps == 13)

    var plain = OpSpec("<NOOP>")
    t.check("default eval", plain.eval(ctx, node).canonical() == "")
    t.check("default exec", plain.exec(ctx, act, node).code == DIRECTIVE_DONE)
    t.check("default enter", plain.enter(ctx, act, node).code == DIRECTIVE_DONE)
    t.check("default resume", plain.resume(ctx, act, node).code == DIRECTIVE_DONE)
    t.check("default unwind", plain.unwind(ctx, act, node, 0).code == DIRECTIVE_PASS)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_tag_ctx failed")
