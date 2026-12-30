# `mxlang::extensions::LlmTags`: LLM provider tag set (extension, not kernel).
#
# `<llm into= provider= timeout=>` emits an `invoke` effect for the host
# `Llm.call` native and binds the completion tree on resume:
#
#   <llm into="answer" provider="auto" timeout="60000">
#     <system><GET path="$in/system"/></system>
#     <user><GET path="$in/question"/></user>
#   </llm>
#
# Transcript mode (step 2) replaces <user> with a cursor into the
# append-only transcript log; the driver materializes messages at
# dispatch and verifies the chain/params pins. The tag stays pure:
#
#   <llm into="answer">
#     <conv><GET path="conv_id"/></conv>
#     <upto><GET path="next_seq"/></upto>
#     <chain><GET path="head"/></chain>
#   </llm>
#
# The provider owns its tag; execution (HTTP, fallback, credentials) is the
# host native's job. No network, no config, no kernel edit: this file only
# builds the request and reads the result through `TagCtx`, exactly like
# `DbTags`/`ActorTags`.
from mxtree import XMLform

from ..activation import Activation
from ..common import fnv1a, x_attr, x_child, x_count, x_tag, x_text
from ..directive import DIRECTIVE_DONE, DIRECTIVE_YIELD, Directive
from ..op_spec import OpSpec
from ..registry import Registry
from ..tag_ctx import TagCtx


comptime LLM_NATIVE = "Llm.call"
comptime INVOKE_EFFECT = "invoke"

# Extension-owned fault subcode. The base code is always `native`.
comptime LLM_SUBCODE_PROVIDER = "provider"


def llm_fault(subcode: String, message: String) raises:
    raise Error("native: " + subcode + ": " + message)


def _child(node: XMLform, tag: String) raises -> Optional[XMLform]:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == tag:
            return Optional[XMLform](child.copy())
    return Optional[XMLform]()


def _eval_wrapper(mut ctx: TagCtx, node: XMLform, tag: String) raises -> String:
    var wrapper = _child(node, tag)
    if not wrapper:
        return String()
    var inner = wrapper.value().copy()
    if x_count(inner) == 1:
        return ctx.eval(x_child(inner, 0)).canonical()
    if x_count(inner) == 0:
        return x_text(inner)
    raise Error("static: <llm><" + tag + "> needs one expression")


def _digits(text: String) -> Bool:
    if text.byte_length() == 0:
        return False
    for c in text.codepoint_slices():
        if c < "0" or c > "9":
            return False
    return True


def params_hash_of(
    provider: String,
    system: String,
    conv: String,
    upto: String,
    toolset_version: String = "",
    allowed_tools: String = "",
    render_ver: String = "1",
    tool_choice: String = "",
) -> String:
    # P4 encoding (mirrored by the host; keep byte-identical): fields
    # [v1, provider, system, conv, upto, toolset_version, allowed_tools,
    # render_ver, tool_choice], each length-prefixed as "<bytes>:<field>",
    # fnv1a of the concatenation. Step 3b-3: render_ver folded in ("1" =
    # §7 neutral materialization rules) so a rules change changes the pin;
    # toolset_version/allowed_tools stay empty until the 3c step turn
    # supplies them from frozen actor state. tool_choice (round 9) is
    # folded in too: a forced tool on a later step must not replay as a
    # free choice (or vice versa) under the same pin.
    var enc = String("2:v1")
    enc += String(provider.byte_length()) + ":" + provider.copy()
    enc += String(system.byte_length()) + ":" + system.copy()
    enc += String(conv.byte_length()) + ":" + conv.copy()
    enc += String(upto.byte_length()) + ":" + upto.copy()
    enc += String(toolset_version.byte_length()) + ":" + toolset_version.copy()
    enc += String(allowed_tools.byte_length()) + ":" + allowed_tools.copy()
    enc += String(render_ver.byte_length()) + ":" + render_ver.copy()
    enc += String(tool_choice.byte_length()) + ":" + tool_choice.copy()
    return String(fnv1a(enc))


def llm_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(INVOKE_EFFECT)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: llm missing 'into'")
    var timeout = x_attr(node, "timeout", "")
    if timeout.byte_length() > 0 and not _digits(timeout):
        raise Error("static: llm 'timeout' must be a millisecond count")
    var has_user = _child(node, "user")
    var has_conv = _child(node, "conv")
    if has_conv:
        if has_user:
            raise Error("static: <llm> conv mode forbids <user>")
        if not _child(node, "upto") or not _child(node, "chain"):
            raise Error("static: <llm> conv mode needs <upto> and <chain>")
    elif not has_user:
        raise Error("static: <llm> needs <user>")
    # Mode-child table: user mode is a one-shot prompt and llm_exec
    # reads only <system>/<user> there, so conv-mode clauses would be
    # silently discarded — reject them at load instead, mirroring the
    # conv-mode <user> ban above. Mirrored in mxloom's check_llm;
    # vectors in tests/test_extension_llm.mojo.
    if not has_conv:
        for i in range(x_count(node)):
            var tag = x_tag(x_child(node, i))
            if (
                tag == "toolset_version" or tag == "allowed_tools"
                or tag == "tool_choice"
            ):
                raise Error(
                    "static: <" + tag + "> is only valid in conv mode;"
                    " user mode sends no tools"
                )
            if tag == "upto" or tag == "chain":
                raise Error(
                    "static: <" + tag + "> is only valid in conv mode;"
                    " user mode has no transcript cursor"
                )
    for i in range(x_count(node)):
        var tag = x_tag(x_child(node, i))
        if (
            tag != "system" and tag != "user" and tag != "conv"
            and tag != "upto" and tag != "chain"
            and tag != "toolset_version" and tag != "allowed_tools"
            and tag != "tool_choice"
        ):
            raise Error("static: unexpected <" + tag + "> in <llm>")
    try:
        _ = ctx.bind_native(LLM_NATIVE)
    except:
        raise Error("static: unknown invokable 'Llm.call'")


def llm_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var id = ctx.bind_native(LLM_NATIVE)
    if not ctx.allowed_caps.allows_names(ctx.native_caps(id)):
        raise Error("denied: invokable 'Llm.call' is not allowed")
    var input = XMLform("request")
    var provider = input.addElement("provider")
    _ = provider.setText(x_attr(node, "provider", "auto"))
    var timeout = x_attr(node, "timeout", "")
    if timeout.byte_length() > 0:
        var timeout_el = input.addElement("timeout")
        _ = timeout_el.setText(timeout.copy())
    var system = _eval_wrapper(ctx, node, "system")
    if system.byte_length() > 0:
        var system_el = input.addElement("system")
        _ = system_el.setText(system.copy())
    var conv = _eval_wrapper(ctx, node, "conv")
    if conv.byte_length() > 0:
        # Transcript mode (step 2): the driver materializes messages from
        # the append-only log at dispatch; the tag only pins the cursor.
        var upto = _eval_wrapper(ctx, node, "upto")
        var chain = _eval_wrapper(ctx, node, "chain")
        var conv_el = input.addElement("conv")
        _ = conv_el.setText(conv.copy())
        var upto_el = input.addElement("upto")
        _ = upto_el.setText(upto.copy())
        var chain_el = input.addElement("chain")
        _ = chain_el.setText(chain.copy())
        var toolset_version = _eval_wrapper(ctx, node, "toolset_version")
        var allowed_tools = _eval_wrapper(ctx, node, "allowed_tools")
        if toolset_version.byte_length() > 0:
            var tv_el = input.addElement("toolset_version")
            _ = tv_el.setText(toolset_version.copy())
        if allowed_tools.byte_length() > 0:
            var at_el = input.addElement("allowed_tools")
            _ = at_el.setText(allowed_tools.copy())
        # Forced tool for this step (round 9), e.g. submit_report on the
        # last step: an expression child so a workflow can decide it.
        var tool_choice = _eval_wrapper(ctx, node, "tool_choice")
        if tool_choice.byte_length() > 0:
            var tc_el = input.addElement("tool_choice")
            _ = tc_el.setText(tool_choice.copy())
        var ph = input.addElement("params_hash")
        _ = ph.setText(
            params_hash_of(
                x_attr(node, "provider", "auto"), system.copy(),
                conv.copy(), upto.copy(),
                toolset_version.copy(), allowed_tools.copy(),
                tool_choice=tool_choice.copy(),
            )
        )
    else:
        var user_el = input.addElement("user")
        _ = user_el.setText(_eval_wrapper(ctx, node, "user"))
    var request = XMLform("invoke")
    _ = request.setAttribute("id", String(id))
    _ = request.setAttribute("name", LLM_NATIVE)
    var body = request.addElement("in")
    _ = body.setText(input.toString())
    ctx.emit(ctx.effect_kind(INVOKE_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def llm_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var result = ctx.result()
    var into = x_attr(node, "into", "")
    if result.is_tree():
        ctx.write(into, result.tree.value().copy())
    else:
        var box = XMLform("v")
        _ = box.setText(result.value.canonical())
        ctx.write(into, box)
    return Directive(DIRECTIVE_DONE)


struct LlmTags:
    @staticmethod
    def register(mut reg: Registry) raises:
        reg.set_provider("llm", "1")
        _ = reg.register_effect(INVOKE_EFFECT)
        reg.register_op(
            OpSpec(
                "llm",
                "into provider timeout",
                "SYSTEM? CONV? UPTO? CHAIN? USER? TOOL_CHOICE?",
                validate=llm_validate,
                exec=llm_exec,
                resume=llm_resume,
            )
        )

    @staticmethod
    def registry() raises -> Registry:
        var reg = Registry()
        LlmTags.register(reg)
        return reg^
