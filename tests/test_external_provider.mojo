# M2 proof: a test-defined provider (outside mxlang.extensions) composes through
# the Registry merge/freeze door and extends behavior only via an emitted effect.
# No kernel edits, no global registry.
from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    Activation,
    Directive,
    EffectResult,
    FrozenRegistry,
    Machine,
    OpSpec,
    Program,
    Registry,
    TagCtx,
    Unit,
    Value,
    embedding_authoring_registry,
    x_attr,
)
from mxlang.composition import merge_registries
from mxlang.directive import DIRECTIVE_DONE, DIRECTIVE_YIELD
from mxlang.validate_unit import link_and_validate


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


comptime PING_EFFECT = "ping"


def ping_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var payload = XMLform("ping")
    _ = payload.setAttribute("name", x_attr(node, "name", ""))
    ctx.emit(ctx.effect_kind(PING_EFFECT), payload)
    return Directive(DIRECTIVE_YIELD)


def ping_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _ = node
    ctx.set_return(Value.from_text(ctx.result().canonical()))
    return Directive(DIRECTIVE_DONE)


def external_provider() raises -> Registry:
    # Provider-owned authoring surface: a plain Registry value, no singleton.
    var reg = Registry()
    reg.set_provider("external", "1")
    _ = reg.register_effect(PING_EFFECT)
    reg.register_op(
        OpSpec("PING", "name", "", exec=ping_exec, resume=ping_resume)
    )
    return reg^


def composed_frozen() raises -> FrozenRegistry:
    return merge_registries(embedding_authoring_registry(), external_provider()).freeze()


def main() raises:
    print("M2 external provider composition")
    var t = Tally()

    var frozen = composed_frozen()
    var source = XMLform.parse(
        "<workflow name='p' version='1'><PING name='x'/></workflow>"
    )
    var sources = List[XMLform]()
    sources.append(source.copy())
    var program = Program(sources^, frozen.copy())
    var machine = Machine(program^, XMLform("data"))
    machine.run()

    t.check("composed provider parks as effect", machine.status == STATUS_EFFECT)
    var pending = machine.pending_effect.value().copy()
    t.check("effect kind is provider-owned ping", pending.kind == frozen.effect_id(PING_EFFECT))
    t.check("effect payload is provider-owned", pending.payload.tag() == "ping")
    t.check("effect payload carries arg", x_attr(pending.payload, "name", "") == "x")

    machine.resume_effect(EffectResult.from_value(Value.from_text("pong")))
    machine.run()
    t.check("resume completes", machine.status == STATUS_DONE)
    t.check("result comes from provider resume", machine.has_result() and machine.result().canonical() == "pong")

    # Same source without the provider: behavior changes only by composition.
    var base_only = embedding_authoring_registry().freeze()
    t.check("effect kind absent without provider", base_only.effect_id(PING_EFFECT) < 0)
    var bad_sources = List[XMLform]()
    bad_sources.append(source.copy())
    var bad_program = Program(bad_sources^, base_only)
    var bad_machine = Machine(bad_program^, XMLform("data"))
    var unknown = False
    try:
        bad_machine.run()
    except e:
        unknown = String(e).find("unknown tag") >= 0
    t.check("without provider tag faults as unknown", unknown or bad_machine.status == STATUS_FAULTED)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_external_provider failed")
