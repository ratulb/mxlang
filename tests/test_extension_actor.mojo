# M2: one message/actor tag as an extension/provider (`SEND`).
from mxtree import XMLform

from mxlang import (
    CapabilitySet,
    EFFECT_PART_TREE,
    EFFECT_PART_VALUE,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    EffectPart,
    EffectResult,
    FrozenRegistry,
    Machine,
    Value,
    all_capabilities,
    capability_policy,
    embedding_authoring_registry,
    get_path,
    x_attr,
    x_text,
)
from mxlang.extensions import ActorTags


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


def value_part(name: String, text: String) -> EffectPart:
    var part = EffectPart()
    part.name = name
    part.kind = EFFECT_PART_VALUE
    part.value = Value.from_text(text)
    return part^


def actor_registry(allowed: CapabilitySet = all_capabilities()) raises -> FrozenRegistry:
    var reg = embedding_authoring_registry()
    ActorTags.register(reg)
    reg.allowed_caps = allowed.copy()
    return reg.freeze()


def send_machine(source: String, data: String = "<data/>") raises -> Machine:
    return Machine(XMLform.parse(source), XMLform.parse(data), actor_registry())


def tree_part(name: String, tree: XMLform) raises -> EffectPart:
    var part = EffectPart()
    part.name = name
    part.kind = EFFECT_PART_TREE
    part.tree = Optional[XMLform](tree.clone())
    return part^


def main() raises:
    print("M2 message/actor extension tag")
    var t = Tally()

    var m = send_machine(
        "<workflow name='msg' version='1'>"
        "<SEND to='ui' type='request' corr='t1' into='ack'>"
        "<CONCAT><TEXT>he</TEXT><TEXT>llo</TEXT></CONCAT>"
        "</SEND></workflow>"
    )
    m.run()
    t.check("send parks", m.status == STATUS_EFFECT)
    var effect = m.pending_effect.value().copy()
    t.check("message effect kind", effect.kind == actor_registry().effect_id("message"))
    t.check("message effect seq", effect.seq == 0)
    t.check("message to", x_attr(effect.payload, "to", "") == "ui")
    t.check("message type", x_attr(effect.payload, "type", "") == "request")
    t.check("message corr", x_attr(effect.payload, "corr", "") == "t1")
    t.check("message payload", x_text(effect.payload.child(0)) == "hello")
    t.check("no ack before resume", path_text(m.data(), "ack") == "")

    var sent = List[EffectPart]()
    sent.append(value_part("status", "sent"))
    sent.append(value_part("ack", "ok"))
    m.resume_effect(EffectResult.from_parts(sent^))
    t.check("send resume done", m.status == STATUS_DONE)
    t.check("send resume wrote ack", path_text(m.data(), "ack") == "ok")

    var tree_ack = send_machine(
        "<workflow name='msg' version='1'>"
        "<SEND to='ui' into='ack'><TEXT>x</TEXT></SEND>"
        "</workflow>"
    )
    tree_ack.run()
    tree_ack.resume_effect(EffectResult.from_tree(XMLform.parse("<receipt><id>9</id></receipt>")))
    t.check("tree result done", tree_ack.status == STATUS_DONE)
    t.check("tree result written", path_text(tree_ack.data(), "ack/id") == "9")

    var value_ack = send_machine(
        "<workflow name='msg' version='1'>"
        "<SEND to='ui' into='ack'><TEXT>x</TEXT></SEND>"
        "</workflow>"
    )
    value_ack.run()
    value_ack.resume_effect(EffectResult.from_value(Value.from_text("plain")))
    t.check("value result written", path_text(value_ack.data(), "ack") == "plain")

    var failed_machine = send_machine(
        "<workflow name='msg' version='1'>"
        "<SEND to='ui'><TEXT>x</TEXT></SEND></workflow>"
    )
    failed_machine.run()
    var failed = List[EffectPart]()
    failed.append(value_part("status", "failed"))
    failed_machine.resume_effect(EffectResult.from_parts(failed^))
    t.check("failed delivery faults", failed_machine.status == STATUS_FAULTED)
    t.check("failed delivery base code", failed_machine.fault_code() == "native")
    t.check("failed delivery subcode", failed_machine.fault.subcode == "transient")

    var rejected_machine = send_machine(
        "<workflow name='msg' version='1'>"
        "<SEND to='ui'><TEXT>x</TEXT></SEND></workflow>"
    )
    rejected_machine.run()
    var rejected = List[EffectPart]()
    rejected.append(value_part("status", "rejected"))
    rejected_machine.resume_effect(EffectResult.from_parts(rejected^))
    t.check("rejected delivery subcode", rejected_machine.fault.subcode == "conflict")

    var denied = Machine(
        XMLform.parse(
            "<workflow name='msg' version='1'>"
            "<SEND to='ui'><TEXT>x</TEXT></SEND></workflow>"
        ),
        XMLform("data"),
        actor_registry(capability_policy("pure,read,write")),
    )
    denied.run()
    t.check("send without cap faults", denied.status == STATUS_FAULTED)
    t.check("send without cap base code", denied.fault_code() == "denied")

    var bad_to = False
    try:
        _ = send_machine(
            "<workflow name='msg' version='1'>"
            "<SEND><TEXT>x</TEXT></SEND></workflow>"
        )
    except e:
        bad_to = String(e).find("missing 'to'") >= 0
    t.check("validate requires to", bad_to)

    var bad_from = False
    try:
        _ = send_machine(
            "<workflow name='msg' version='1'>"
            "<SEND to='ui' from='x'><TEXT>y</TEXT></SEND></workflow>"
        )
    except e:
        bad_from = String(e).find("from") >= 0
    t.check("validate rejects author-set from", bad_from)

    var no_payload = False
    try:
        _ = send_machine(
            "<workflow name='msg' version='1'><SEND to='ui'/></workflow>"
        )
    except e:
        no_payload = String(e).find("needs one expression") >= 0
    t.check("validate requires a payload", no_payload)

    var ask = send_machine(
        "<workflow name='msg' version='1'>"
        "<ASK to='worker' type='reserve' timeout='5000' into='reply'>"
        "<TEXT>42</TEXT></ASK></workflow>"
    )
    ask.run()
    t.check("ask parks", ask.status == STATUS_EFFECT)
    var ask_effect = ask.pending_effect.value().copy()
    t.check("ask kind", x_attr(ask_effect.payload, "kind", "") == "ask")
    t.check("ask timeout", x_attr(ask_effect.payload, "timeout", "") == "5000")
    t.check("ask payload", x_text(ask_effect.payload.child(0)) == "42")
    var replied = List[EffectPart]()
    replied.append(value_part("status", "reply"))
    replied.append(tree_part("reply", XMLform.parse("<reserved><id>9</id></reserved>")))
    ask.resume_effect(EffectResult.from_parts(replied^))
    t.check("ask resume done", ask.status == STATUS_DONE)
    t.check("ask reply written", path_text(ask.data(), "reply/id") == "9")

    var timed = send_machine(
        "<workflow name='msg' version='1'>"
        "<ASK to='worker' timeout='5000'><TEXT>x</TEXT></ASK></workflow>"
    )
    timed.run()
    var timeout_part = List[EffectPart]()
    timeout_part.append(value_part("status", "timeout"))
    timed.resume_effect(EffectResult.from_parts(timeout_part^))
    t.check("ask timeout faults", timed.status == STATUS_FAULTED)
    t.check("ask timeout code", timed.fault_code() == "native")
    t.check("ask timeout subcode", timed.fault.subcode == "timeout")

    var remote = send_machine(
        "<workflow name='msg' version='1'>"
        "<ASK to='worker' timeout='5000'><TEXT>x</TEXT></ASK></workflow>"
    )
    remote.run()
    var remote_part = List[EffectPart]()
    remote_part.append(value_part("status", "fault"))
    remote_part.append(tree_part("fault", XMLform.parse("<fault><message>boom</message></fault>")))
    remote.resume_effect(EffectResult.from_parts(remote_part^))
    t.check("remote fault code", remote.fault_code() == "native")
    t.check("remote fault subcode", remote.fault.subcode == "remote")

    var ask_no_timeout = False
    try:
        _ = send_machine(
            "<workflow name='msg' version='1'>"
            "<ASK to='ui'><TEXT>x</TEXT></ASK></workflow>"
        )
    except e:
        ask_no_timeout = String(e).find("timeout") >= 0
    t.check("validate requires timeout", ask_no_timeout)

    var ask_bad_timeout = False
    try:
        _ = send_machine(
            "<workflow name='msg' version='1'>"
            "<ASK to='ui' timeout='soon'><TEXT>x</TEXT></ASK></workflow>"
        )
    except e:
        ask_bad_timeout = String(e).find("positive millisecond") >= 0
    t.check("validate rejects a bad timeout", ask_bad_timeout)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_extension_actor failed")
