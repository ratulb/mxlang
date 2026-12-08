# `mxlang::extensions::ActorTags`: message provider tag set (extension, not kernel).
#
# `<SEND to= type= corr= from= into=>` emits a `message` effect request and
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
from ..paths import replace_root_contents
from ..registry import Registry
from ..tag_ctx import TagCtx


# Extension-owned capability name. The provider declares the name; the bit is
# assigned only when the embedding registry freezes.
comptime ACTOR_SEND_NAME = "actor-send"
comptime MESSAGE_EFFECT = "message"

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
    var has_from = x_attr(node, "from", "").byte_length() > 0
    if has_from and x_count(node) > 0:
        raise Error("static: SEND cannot combine from and expression")
    if not has_from and x_count(node) != 1:
        raise Error("static: SEND needs one expression or from")


def actor_send_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_actor_send(ctx)
    var request = XMLform("message")
    _ = request.setAttribute("to", x_attr(node, "to", ""))
    _ = request.setAttribute("type", x_attr(node, "type", "request"))
    var corr = x_attr(node, "corr", "")
    if corr.byte_length() > 0:
        _ = request.setAttribute("corr", corr)
    var payload = request.addElement("payload")
    var from_path = x_attr(node, "from", "")
    if from_path.byte_length() > 0:
        var found = ctx.read(from_path)
        if not found:
            raise Error("path: undefined path '" + from_path + "'")
        replace_root_contents(payload, found.value())
    else:
        _ = payload.setText(ctx.eval(x_child(node, 0)).canonical())
    ctx.emit(ctx.effect_kind(MESSAGE_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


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
                "to type corr from into",
                "E?",
                validate=actor_send_validate,
                exec=actor_send_exec,
                resume=actor_send_resume,
            )
        )

    @staticmethod
    def registry() raises -> Registry:
        var reg = Registry()
        ActorTags.register(reg)
        return reg^
