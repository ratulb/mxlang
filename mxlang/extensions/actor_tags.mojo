# `mxlang::extensions::ActorTags`: message provider tag set (extension, not kernel).
#
# `<SEND to= type= corr= into=>` emits a `message` effect request and
# places the delivery result on resume:
#
#   <SEND to="ui" type="request" corr="t1"><TEXT>hello</TEXT></SEND>
#
# The provider owns its tag, its capability bit, and its fault subcodes. Routing
# is the host's job: the extension only builds the request and reads the result
# through `TagCtx`. No scheduler, no mailbox, no kernel edit.
from mxtree import XMLform

from ..activation import Activation
from ..capability import Capability, CapabilitySet
from ..common import x_attr, x_child, x_count
from ..directive import DIRECTIVE_DONE, DIRECTIVE_YIELD, Directive
from ..op_spec import OpSpec
from ..registry import Registry
from ..tag_ctx import TagCtx


# Extension-owned capability name. The provider declares the name; the bit is
# assigned only when the embedding registry freezes.
comptime ACTOR_SEND_NAME = "actor-send"
comptime MESSAGE_EFFECT = "message"
comptime ASK_STATUS_TIMEOUT = "timeout"
comptime ASK_STATUS_FAULT = "fault"
comptime ASK_STATUS_REPLY = "reply"

# Extension-owned fault subcodes. The base code is always `native`.
comptime ACTOR_SUBCODE_TRANSIENT = "transient"
comptime ACTOR_SUBCODE_CONFLICT = "conflict"

comptime STATUS_SENT = "sent"
comptime STATUS_FAILED = "failed"
comptime STATUS_REJECTED = "rejected"


def actor_capabilities() raises -> CapabilitySet:
    var caps = CapabilitySet()
    caps.add(Capability(ACTOR_SEND_NAME))
    return caps^


def actor_fault(subcode: String, message: String) raises:
    raise Error("native: " + subcode + ": " + message)


def _require_actor_send(ctx: TagCtx) raises:
    if not ctx.allowed_caps.allows_name(ACTOR_SEND_NAME):
        raise Error("denied: capability 'actor-send' not granted")


def _write_value(mut ctx: TagCtx, path: String, text: String) raises:
    if path.byte_length() == 0:
        return
    var box = XMLform("v")
    _ = box.setText(text)
    ctx.write(path, box)


def actor_send_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(MESSAGE_EFFECT)
    if x_attr(node, "to", "").byte_length() == 0:
        raise Error("static: SEND missing 'to'")
    if node.hasAttribute("from"):
        raise Error("static: SEND no longer accepts 'from'; the host stamps it")
    if x_count(node) != 1:
        raise Error("static: SEND needs one expression")


def actor_send_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_actor_send(ctx)
    var request = XMLform("message")
    _ = request.setAttribute("kind", "tell")
    _ = request.setAttribute("to", x_attr(node, "to", ""))
    _ = request.setAttribute("type", x_attr(node, "type", "request"))
    var corr = x_attr(node, "corr", "")
    if corr.byte_length() > 0:
        _ = request.setAttribute("corr", corr)
    var payload = request.addElement("payload")
    _ = payload.setText(ctx.eval(x_child(node, 0)).canonical())
    ctx.emit(ctx.effect_kind(MESSAGE_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def _digits(text: String) -> Bool:
    if text.byte_length() == 0:
        return False
    for c in text.codepoint_slices():
        if c < "0" or c > "9":
            return False
    return True


def actor_ask_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(MESSAGE_EFFECT)
    if x_attr(node, "to", "").byte_length() == 0:
        raise Error("static: ASK missing 'to'")
    if node.hasAttribute("from"):
        raise Error("static: ASK no longer accepts 'from'; the host stamps it")
    if x_count(node) != 1:
        raise Error("static: ASK needs one expression")
    var timeout = x_attr(node, "timeout", "")
    if timeout.byte_length() == 0:
        raise Error("static: ASK missing 'timeout'")
    if not _digits(timeout) or Int(timeout) == 0:
        raise Error("static: ASK 'timeout' must be a positive millisecond count")


def actor_ask_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_actor_send(ctx)
    var request = XMLform("message")
    _ = request.setAttribute("kind", "ask")
    _ = request.setAttribute("to", x_attr(node, "to", ""))
    _ = request.setAttribute("type", x_attr(node, "type", "request"))
    _ = request.setAttribute("timeout", x_attr(node, "timeout", ""))
    var corr = x_attr(node, "corr", "")
    if corr.byte_length() > 0:
        _ = request.setAttribute("corr", corr)
    var payload = request.addElement("payload")
    _ = payload.setText(ctx.eval(x_child(node, 0)).canonical())
    ctx.emit(ctx.effect_kind(MESSAGE_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def actor_ask_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var result = ctx.result()
    var status = String(ASK_STATUS_REPLY)
    var status_part = result.part("status")
    if status_part:
        status = status_part.value().value.canonical()
    if status == ASK_STATUS_TIMEOUT:
        raise Error("native: timeout: ask timed out")
    if status == ASK_STATUS_FAULT:
        var detail = String("remote ask failed")
        var fault_part = result.part("fault")
        if fault_part:
            if fault_part.value().is_tree():
                detail = fault_part.value().tree.value().toString()
            else:
                detail = fault_part.value().value.canonical()
        raise Error("native: remote: " + detail)
    var into = x_attr(node, "into", "")
    if into.byte_length() == 0:
        return Directive(DIRECTIVE_DONE)
    var reply = result.part("reply")
    if reply:
        if reply.value().is_tree():
            ctx.write(into, reply.value().tree.value().copy())
        else:
            _write_value(ctx, into, reply.value().value.canonical())
    elif result.is_tree():
        ctx.write(into, result.tree.value().copy())
    else:
        _write_value(ctx, into, result.value.canonical())
    return Directive(DIRECTIVE_DONE)


def actor_send_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var result = ctx.result()
    var status = String(STATUS_SENT)
    var status_part = result.part("status")
    if status_part:
        status = status_part.value().value.canonical()
    if status == STATUS_FAILED:
        actor_fault(ACTOR_SUBCODE_TRANSIENT, "message delivery failed")
    elif status == STATUS_REJECTED:
        actor_fault(ACTOR_SUBCODE_CONFLICT, "message rejected")
    var into = x_attr(node, "into", "")
    if into.byte_length() > 0:
        var ack = result.part("ack")
        if ack:
            if ack.value().is_tree():
                ctx.write(into, ack.value().tree.value().copy())
            else:
                _write_value(ctx, into, ack.value().value.canonical())
        elif result.is_tree():
            ctx.write(into, result.tree.value().copy())
        else:
            _write_value(ctx, into, result.value.canonical())
    return Directive(DIRECTIVE_DONE)


struct ActorTags:
    @staticmethod
    def register(mut reg: Registry) raises:
        reg.set_provider("actor", "1")
        reg.register_capabilities(actor_capabilities())
        _ = reg.register_effect(MESSAGE_EFFECT)
        reg.register_op(
            OpSpec(
                "SEND",
                "to type corr into",
                "E",
                validate=actor_send_validate,
                exec=actor_send_exec,
                resume=actor_send_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "ASK",
                "to type corr timeout into",
                "E",
                validate=actor_ask_validate,
                exec=actor_ask_exec,
                resume=actor_ask_resume,
            )
        )

    @staticmethod
    def registry() raises -> Registry:
        var reg = Registry()
        ActorTags.register(reg)
        return reg^
