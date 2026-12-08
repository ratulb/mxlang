# `mxlang::target_invoke`: INVOKE_STATIC on the target kernel (pure natives).
from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_EFFECT,
    Machine,
    Echo,
    EffectResult,
    FsRead,
    XmlParse,
    capability_policy,
    get_path,
    target_authoring_registry,
    x_attr,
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


def val(data: XMLform, path: String) raises -> String:
    var found = get_path(data, path)
    if not found:
        return String("<missing>")
    return x_text(found.value())


def main() raises:
    print("mxlang target INVOKE_STATIC")
    var t = Tally()

    var reg = target_authoring_registry()
    reg.register_native[XmlParse]()
    reg.allowed_caps = capability_policy("all")
    var m1 = Machine(
        XMLform.parse(
            "<SEQ><INVOKE_STATIC name='Xml.parse' into='p' from='payload'/>"
            "</SEQ>"
        ),
        XMLform.parse(
            "<data><payload><text>&lt;x&gt;1&lt;/x&gt;</text></payload></data>"
        ),
        reg.freeze(),
    )
    m1.run()
    t.check("pure invoke DONE", m1.status == STATUS_DONE)
    t.check("pure invoke wrote", val(m1.data(), "p") == "<x>1</x>")

    var reg_denied = target_authoring_registry()
    reg_denied.register_native[FsRead]()
    reg_denied.allowed_caps = capability_policy("pure")
    var denied = False
    try:
        _ = Machine(
            XMLform.parse(
                "<INVOKE_STATIC name='Fs.read' into='f' from='p'/>"
            ),
            XMLform.parse("<data><p><path>x</path></p></data>"),
            reg_denied.freeze(),
        )
    except e:
        denied = String(e).find("capabilities") >= 0
    t.check("capability denied at load", denied)

    var reg_effect = target_authoring_registry()
    reg_effect.register_native[Echo]()
    reg_effect.allowed_caps = capability_policy("all")
    var m3 = Machine(
        XMLform.parse(
            "<INVOKE_STATIC name='Echo' into='e' from='payload'/>"
        ),
        XMLform.parse("<data><payload><mode>fail</mode></payload></data>"),
        reg_effect.freeze(),
    )
    m3.run()
    t.check("effect native parks", m3.status == STATUS_EFFECT)
    var effect_payload = m3.pending_effect.value().payload
    t.check("effect payload is invoke", x_tag(effect_payload) == "invoke")
    t.check("effect payload names native", x_attr(effect_payload, "name", "") == "Echo")
    m3.resume_effect(EffectResult.from_tree(XMLform.parse("<ok>yes</ok>")))
    t.check("effect resume DONE", m3.status == STATUS_DONE)
    t.check("effect result written", val(m3.data(), "e") == "yes")

    var reg_missing = target_authoring_registry()
    reg_missing.register_native[XmlParse]()
    var missing_into = False
    try:
        _ = Machine(
            XMLform.parse(
                "<INVOKE_STATIC name='Xml.parse'><TEXT>x</TEXT>"
                "</INVOKE_STATIC>"
            ),
            XMLform("data"),
            reg_missing.freeze(),
        )
    except e:
        missing_into = String(e).find("missing 'into'") >= 0
    t.check("missing into rejected", missing_into)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_target_invoke failed")
