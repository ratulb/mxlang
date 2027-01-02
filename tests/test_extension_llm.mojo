# <llm> provider tag: pure contract expands to an invoke effect.
from mxtree import XMLform

from mxlang import (
    CapabilitySet,
    Invokable,
    NativeCtx,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    EffectResult,
    FrozenRegistry,
    InvokableTable,
    Machine,
    all_capabilities,
    capability_policy,
    embedding_authoring_registry,
    fnv1a,
    get_path,
    native_spec,
    x_attr,
    x_text,
)
from mxlang.extensions import LlmTags, ToolInvokeTags


struct FakeLlm(Invokable):
    comptime NAME: StaticString = "Llm.call"
    comptime CAPS: StaticString = "net"
    comptime IS_EFFECT: Bool = True

    @staticmethod
    def invoke(input: XMLform, output: XMLform, ctx: NativeCtx) raises:
        _ = input
        _ = output
        _ = ctx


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


def path_text(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("")
    return x_text(found.value())


def llm_registry(
    allowed: CapabilitySet = all_capabilities(),
) raises -> FrozenRegistry:
    var reg = embedding_authoring_registry()
    LlmTags.register(reg)
    reg.invokable = InvokableTable(native_spec[FakeLlm]())
    reg.allowed_caps = allowed.copy()
    return reg.freeze()


def llm_machine(source: String, data: String = "<data/>") raises -> Machine:
    return Machine(XMLform.parse(source), XMLform.parse(data), llm_registry())


def child_text(node: XMLform, tag: String) -> String:
    for child in node.children():
        if child.tag() == tag:
            return child.text()
    return String("")


def main() raises:
    print("<llm> extension tag")
    var t = Tally()

    var m = llm_machine(
        "<workflow name='chat' version='1'>"
        "<llm into='answer' provider='auto'>"
        "<system><TEXT>be brief</TEXT></system>"
        "<user><GET path='in/question'/></user>"
        "</llm></workflow>",
        "<data><in><question>hi?</question></in></data>",
    )
    m.run()
    if m.status != STATUS_EFFECT:
        print("status=" + String(m.status) + " fault=" + m.fault_code() + ": " + m.fault.message)
    t.check("llm parks", m.status == STATUS_EFFECT)
    var effect = m.pending_effect.value().copy()
    t.check("invoke effect kind", effect.kind == llm_registry().effect_id("invoke"))
    t.check("invoke name", x_attr(effect.payload, "name", "") == "Llm.call")
    var body = child_text(effect.payload, "in")
    var input = XMLform.parse(body)
    t.check("input provider", child_text(input, "provider") == "auto")
    t.check("input system", child_text(input, "system") == "be brief")
    t.check("input user", child_text(input, "user") == "hi?")
    t.check("no answer before resume", path_text(m.data(), "answer") == "")

    m.resume_effect(
        EffectResult.from_tree(
            XMLform.parse(
                "<completion backend='echo'><text>echo: hi?</text></completion>"
            )
        )
    )
    t.check("resume done", m.status == STATUS_DONE)
    t.check("completion written", path_text(m.data(), "answer/text") == "echo: hi?")

    var denied = Machine(
        XMLform.parse(
            "<workflow name='chat' version='1'>"
            "<llm into='answer'><user><TEXT>q</TEXT></user></llm></workflow>"
        ),
        XMLform("data"),
        llm_registry(capability_policy("pure,read")),
    )
    denied.run()
    t.check("llm without net cap faults", denied.status == STATUS_FAULTED)
    t.check("llm denied base code", denied.fault_code() == "denied")

    var no_user = False
    try:
        _ = llm_machine(
            "<workflow name='chat' version='1'>"
            "<llm into='answer'><system><TEXT>s</TEXT></system></llm></workflow>"
        )
    except e:
        no_user = "needs <user>" in String(e)
    t.check("validate requires user", no_user)

    var no_into = False
    try:
        _ = llm_machine(
            "<workflow name='chat' version='1'>"
            "<llm><user><TEXT>q</TEXT></user></llm></workflow>"
        )
    except e:
        no_into = "missing 'into'" in String(e)
    t.check("validate requires into", no_into)

    var conv_m = llm_machine(
        "<workflow name='chat' version='1'>"
        "<llm into='answer' provider='auto'>"
        "<system><TEXT>be brief</TEXT></system>"
        "<conv><TEXT>c1</TEXT></conv>"
        "<upto><NUM>3</NUM></upto>"
        "<chain><TEXT>sha256:head</TEXT></chain>"
        "</llm></workflow>"
    )
    conv_m.run()
    t.check("llm conv parks", conv_m.status == STATUS_EFFECT)
    var conv_req = conv_m.pending_effect.value().payload.copy()
    var conv_in = XMLform.parse(child_text(conv_req, "in"))
    t.check("conv request conv", child_text(conv_in, "conv") == "c1")
    t.check("conv request upto", child_text(conv_in, "upto") == "3")
    t.check("conv request chain", child_text(conv_in, "chain") == "sha256:head")
    t.check("conv request no user", child_text(conv_in, "user") == "")
    t.check(
        "conv request params_hash",
        child_text(conv_in, "params_hash") == "4530260250464269378",
    )

    var tools_m = llm_machine(
        "<workflow name='chat' version='1'>"
        "<llm into='answer' provider='auto'>"
        "<system><TEXT>be brief</TEXT></system>"
        "<conv><TEXT>c1</TEXT></conv>"
        "<upto><NUM>3</NUM></upto>"
        "<chain><TEXT>sha256:head</TEXT></chain>"
        "<toolset_version><TEXT>sha256:v1</TEXT></toolset_version>"
        "<allowed_tools><TEXT>read_file</TEXT></allowed_tools>"
        "</llm></workflow>"
    )
    tools_m.run()
    var tools_req = tools_m.pending_effect.value().payload.copy()
    var tools_in = XMLform.parse(child_text(tools_req, "in"))
    t.check(
        "conv request carries toolset_version",
        child_text(tools_in, "toolset_version") == "sha256:v1",
    )
    t.check(
        "conv request carries allowed_tools",
        child_text(tools_in, "allowed_tools") == "read_file",
    )
    t.check(
        "toolset slots change params_hash",
        child_text(tools_in, "params_hash") != "4530260250464269378",
    )

    # Round 9: a forced tool_choice is part of the pin - a forced call
    # can never replay as a free choice (or a different forced tool).
    var forced_m = llm_machine(
        "<workflow name='chat' version='1'>"
        "<llm into='answer' provider='auto'>"
        "<system><TEXT>be brief</TEXT></system>"
        "<conv><TEXT>c1</TEXT></conv>"
        "<upto><NUM>3</NUM></upto>"
        "<chain><TEXT>sha256:head</TEXT></chain>"
        "<tool_choice><TEXT>submit_report</TEXT></tool_choice>"
        "</llm></workflow>"
    )
    forced_m.run()
    var forced_req = forced_m.pending_effect.value().payload.copy()
    var forced_in = XMLform.parse(child_text(forced_req, "in"))
    t.check(
        "conv request carries tool_choice",
        child_text(forced_in, "tool_choice") == "submit_report",
    )
    t.check(
        "tool_choice changes params_hash",
        child_text(forced_in, "params_hash") == "11256488713690839833",
    )

    # Plan 0.3: model settings attrs ride the input in both modes and
    # fold into the conv pin (appended only when set, so the pins above
    # are unchanged). A replay under different settings must diverge.
    var settings_m = llm_machine(
        "<workflow name='chat' version='1'>"
        "<llm into='answer' provider='auto' temperature='0.2'"
        " reasoning='high' max_tokens='4096'>"
        "<system><TEXT>be brief</TEXT></system>"
        "<conv><TEXT>c1</TEXT></conv>"
        "<upto><NUM>3</NUM></upto>"
        "<chain><TEXT>sha256:head</TEXT></chain>"
        "</llm></workflow>"
    )
    settings_m.run()
    var settings_req = settings_m.pending_effect.value().payload.copy()
    var settings_in = XMLform.parse(child_text(settings_req, "in"))
    t.check(
        "conv request carries temperature",
        child_text(settings_in, "temperature") == "0.2",
    )
    t.check(
        "conv request carries reasoning",
        child_text(settings_in, "reasoning") == "high",
    )
    t.check(
        "conv request carries max_tokens",
        child_text(settings_in, "max_tokens") == "4096",
    )
    t.check(
        "settings change params_hash",
        child_text(settings_in, "params_hash") == "8287977843326252687",
    )

    var user_settings = llm_machine(
        "<workflow name='chat' version='1'>"
        "<llm into='answer' temperature='0' reasoning='low'>"
        "<user><TEXT>q</TEXT></user></llm></workflow>"
    )
    user_settings.run()
    var us_req = user_settings.pending_effect.value().payload.copy()
    var us_in = XMLform.parse(child_text(us_req, "in"))
    t.check(
        "user request carries temperature",
        child_text(us_in, "temperature") == "0",
    )
    t.check(
        "user request carries reasoning",
        child_text(us_in, "reasoning") == "low",
    )

    var budget_m = llm_machine(
        "<workflow name='chat' version='1'>"
        "<llm into='answer' max_total_tokens='1000'>"
        "<conv><TEXT>c1</TEXT></conv>"
        "<upto><NUM>0</NUM></upto>"
        "<chain><TEXT>sha256:head</TEXT></chain>"
        "</llm></workflow>"
    )
    budget_m.run()
    var budget_req = budget_m.pending_effect.value().payload.copy()
    var budget_in = XMLform.parse(child_text(budget_req, "in"))
    t.check(
        "request carries max_total_tokens",
        child_text(budget_in, "max_total_tokens") == "1000",
    )
    # Reviewers Q2: user mode skips conv materialization, so the
    # budget attribute is rejected at load there, never ignored.
    var budget_user_rejected = False
    try:
        _ = llm_machine(
            "<workflow name='chat' version='1'>"
            "<llm into='answer' max_total_tokens='1000'>"
            "<user><TEXT>q</TEXT></user></llm></workflow>"
        )
    except e:
        budget_user_rejected = "static:" in String(e)
    t.check("user-mode max_total_tokens rejected", budget_user_rejected)

    for bad in [
        String(" temperature='2.5'"),
        String(" temperature='abc'"),
        String(" temperature='1.2.3'"),
        String(" max_tokens='12x'"),
        String(" max_total_tokens='10k'"),
        String(" reasoning='max'"),
    ]:
        var rejected = False
        try:
            _ = llm_machine(
                "<workflow name='chat' version='1'><llm into='answer'"
                + bad
                + "><user><TEXT>q</TEXT></user></llm></workflow>"
            )
        except e:
            rejected = "static:" in String(e)
        t.check("validate rejects bad setting" + bad, rejected)

    var both = False
    try:
        _ = llm_machine(
            "<workflow name='chat' version='1'>"
            "<llm into='answer'><conv><TEXT>c1</TEXT></conv>"
            "<upto><NUM>0</NUM></upto><chain><TEXT>h</TEXT></chain>"
            "<user><TEXT>q</TEXT></user></llm></workflow>"
        )
    except e:
        both = "forbids <user>" in String(e)
    t.check("validate conv forbids user", both)

    # Mode table: conv-only clauses in user mode are rejected at load
    # (llm_exec would otherwise silently discard them). Mirrored in
    # mxloom's check_llm vectors (tests/test_surgical.mojo).
    for clause in [
        String("<tool_choice><TEXT>required</TEXT></tool_choice>"),
        String("<toolset_version><TEXT>v1</TEXT></toolset_version>"),
        String("<allowed_tools><TEXT>read_file</TEXT></allowed_tools>"),
        String("<upto><NUM>0</NUM></upto>"),
        String("<chain><TEXT>h</TEXT></chain>"),
    ]:
        var rejected = False
        try:
            _ = llm_machine(
                "<workflow name='chat' version='1'>"
                "<llm into='answer'><user><TEXT>q</TEXT></user>"
                + clause
                + "</llm></workflow>"
            )
        except e:
            rejected = "only valid in conv mode" in String(e)
        t.check("validate user mode rejects conv clause " + clause, rejected)

    # INVOKE_TOOL: dynamic name + JSON args text park as a tool invoke.
    var tool_reg = embedding_authoring_registry()
    ToolInvokeTags.register(tool_reg)
    tool_reg.invokable = InvokableTable(native_spec[FakeLlm]())
    tool_reg.allowed_caps = all_capabilities()
    var tool_m = Machine(
        XMLform.parse(
            "<workflow name='t' version='1'>"
            "<INVOKE_TOOL into='out'>"
            "<NAME><TEXT>get_x</TEXT></NAME>"
            "<ARGS><GET path='in/args'/></ARGS>"
            "</INVOKE_TOOL></workflow>"
        ),
        XMLform.parse('<data><in><args>{"a":1}</args></in></data>'),
        tool_reg.freeze(),
    )
    tool_m.run()
    t.check("invoke_tool parks", tool_m.status == STATUS_EFFECT)
    var tool_req = tool_m.pending_effect.value().payload.copy()
    t.check("invoke_tool name attr", x_attr(tool_req, "name", "") == "get_x")
    t.check("invoke_tool tool marker", x_attr(tool_req, "tool", "") == "1")
    t.check(
        "invoke_tool args text",
        child_text(tool_req, "in") == '{"a":1}',
    )
    tool_m.resume_effect(
        EffectResult.from_tree(XMLform.parse("<result>ok</result>"))
    )
    t.check("invoke_tool resume done", tool_m.status == STATUS_DONE)
    t.check("invoke_tool result written", path_text(tool_m.data(), "out") == "ok")

    print(String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("llm extension tag: failures")
