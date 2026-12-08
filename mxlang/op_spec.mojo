# `mxlang::OpSpec` v1: tag-owned authoring record.
# No `mxlang::check`, `mxlang::CheckFn`, `mxlang::mxlang`, `mxlang::Signal`, `mxlang::StepResult`.
from mxtree import XMLform

from .activation import Activation
from .directive import DIRECTIVE_DONE, DIRECTIVE_PASS, Directive
from .numbers import Value
from .tag_ctx import TagCtx


comptime ValidateFn = def(mut TagCtx, XMLform) raises thin -> None
comptime EvalFn = def(mut TagCtx, XMLform) raises thin -> Value
comptime ExecFn = def(mut TagCtx, mut Activation, XMLform) raises thin -> Directive
comptime EnterFn = def(mut TagCtx, mut Activation, XMLform) raises thin -> Directive
comptime ResumeFn = def(mut TagCtx, mut Activation, XMLform) raises thin -> Directive
comptime UnwindFn = def(mut TagCtx, mut Activation, XMLform, Int) raises thin -> Directive


def noop_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx
    _ = node


def noop_eval(mut ctx: TagCtx, node: XMLform) raises -> Value:
    _ = ctx
    _ = node
    return Value()


def noop_exec(mut ctx: TagCtx, mut activation: Activation, node: XMLform) raises -> Directive:
    _ = ctx
    _ = activation
    _ = node
    return Directive(DIRECTIVE_DONE)


def noop_enter(mut ctx: TagCtx, mut activation: Activation, node: XMLform) raises -> Directive:
    _ = ctx
    _ = activation
    _ = node
    return Directive(DIRECTIVE_DONE)


def noop_resume(mut ctx: TagCtx, mut activation: Activation, node: XMLform) raises -> Directive:
    _ = ctx
    _ = activation
    _ = node
    return Directive(DIRECTIVE_DONE)


def noop_unwind(
    mut ctx: TagCtx, mut activation: Activation, node: XMLform, kind: Int
) raises -> Directive:
    _ = ctx
    _ = activation
    _ = node
    _ = kind
    return Directive(DIRECTIVE_PASS)


struct OpSpec(Copyable, Movable):
    var tag: String
    var attrs: String
    var grammar: String
    var provider: String
    var version: String
    var validate: ValidateFn
    var eval: EvalFn
    var exec: ExecFn
    var enter: EnterFn
    var resume: ResumeFn
    var unwind: UnwindFn

    def __init__(
        out self,
        tag: String,
        attrs: String = "",
        grammar: String = "",
        validate: ValidateFn = noop_validate,
        eval: EvalFn = noop_eval,
        exec: ExecFn = noop_exec,
        enter: EnterFn = noop_enter,
        resume: ResumeFn = noop_resume,
        unwind: UnwindFn = noop_unwind,
        provider: String = "",
        version: String = "",
    ):
        self.tag = tag.copy()
        self.attrs = attrs.copy()
        self.grammar = grammar.copy()
        self.provider = provider.copy()
        self.version = version.copy()
        self.validate = validate
        self.eval = eval
        self.exec = exec
        self.enter = enter
        self.resume = resume
        self.unwind = unwind


struct OpEntry(Copyable, Movable):
    var validate: ValidateFn
    var eval: EvalFn
    var exec: ExecFn
    var enter: EnterFn
    var resume: ResumeFn
    var unwind: UnwindFn

    def __init__(out self, spec: OpSpec):
        self.validate = spec.validate
        self.eval = spec.eval
        self.exec = spec.exec
        self.enter = spec.enter
        self.resume = spec.resume
        self.unwind = spec.unwind
