# M2: one DB tag as an extension/provider (`GET_DOCUMENT`).
from mxtree import XMLform

from mxlang import (
    CAP_ALL,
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
    embedding_authoring_registry,
    get_path,
    x_attr,
    x_text,
)
from mxlang.extensions import DB_READ_CAP, DbTags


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


def tree_part(name: String, tree: XMLform) raises -> EffectPart:
    var part = EffectPart()
    part.name = name
    part.kind = EFFECT_PART_TREE
    part.tree = Optional[XMLform](tree.clone())
    return part^


def db_registry() raises -> FrozenRegistry:
    var reg = embedding_authoring_registry()
    DbTags.register(reg)
    reg.allowed_caps = CAP_ALL | DB_READ_CAP
    return reg.freeze()


def one_get(extra: String = "") raises -> Machine:
    return Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<GET_DOCUMENT into='doc' found_into='found' rev_into='rev'"
            + extra
            + ">"
            "<DOC><TEXT>customer</TEXT></DOC>"
            "<KEY><TEXT>c1</TEXT></KEY>"
            "</GET_DOCUMENT>"
            "</workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )


def main() raises:
    print("M2 DB extension tag")
    var t = Tally()

    var m = one_get()
    m.run()
    t.check("db tag parks", m.status == STATUS_EFFECT)
    var effect = m.pending_effect.value().copy()
    t.check("db effect kind", effect.kind == db_registry().effect_id("db"))
    t.check("db effect seq", effect.seq == 0)
    t.check("db request tag", x_attr(effect.payload, "op", "") == "get")
    t.check("db request doc", x_attr(effect.payload, "doc", "") == "customer")
    t.check("db request key", x_text(effect.payload.child(0)) == "c1")
    t.check("no write before resume", path_text(m.data(), "doc") == "")

    var parts = List[EffectPart]()
    parts.append(tree_part("doc", XMLform.parse("<customer><id>c1</id></customer>")))
    parts.append(value_part("found", "true"))
    parts.append(value_part("rev", "7"))
    m.resume_effect(EffectResult.from_parts(parts^))
    t.check("db resume done", m.status == STATUS_DONE)
    t.check("db resume wrote doc", path_text(m.data(), "doc/id") == "c1")
    t.check("db resume wrote found", path_text(m.data(), "found") == "true")
    t.check("db resume wrote rev", path_text(m.data(), "rev") == "7")

    var chain = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<GET_DOCUMENT into='doc' found_into='found'>"
            "<DOC><TEXT>customer</TEXT></DOC>"
            "<KEY><TEXT>c1</TEXT></KEY>"
            "</GET_DOCUMENT>"
            "<SET path='seen'><GET path='found'/></SET>"
            "<GET_DOCUMENT into='doc2'>"
            "<DOC><TEXT>customer</TEXT></DOC>"
            "<KEY><TEXT>c2</TEXT></KEY>"
            "</GET_DOCUMENT>"
            "</workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    chain.run()
    t.check("first in chain parks", chain.pending_effect.value().seq == 0)
    var first = List[EffectPart]()
    first.append(tree_part("doc", XMLform.parse("<customer><id>c1</id></customer>")))
    first.append(value_part("found", "true"))
    chain.resume_effect(EffectResult.from_parts(first^))
    t.check("chain continues to second effect", chain.status == STATUS_EFFECT)
    t.check("effect seq increments", chain.pending_effect.value().seq == 1)
    t.check("chain sees found before second effect", path_text(chain.data(), "seen") == "true")
    var second = List[EffectPart]()
    second.append(tree_part("doc", XMLform.parse("<customer><id>c2</id></customer>")))
    second.append(value_part("found", "true"))
    chain.resume_effect(EffectResult.from_parts(second^))
    t.check("chain done", chain.status == STATUS_DONE)
    t.check("chain second doc", path_text(chain.data(), "doc2/id") == "c2")

    var skip = one_get()
    skip.run()
    var not_found = List[EffectPart]()
    not_found.append(value_part("found", "false"))
    skip.resume_effect(EffectResult.from_parts(not_found^))
    t.check("missing defaults to skip", skip.status == STATUS_DONE)
    t.check("missing wrote found=false", path_text(skip.data(), "found") == "false")
    t.check("missing wrote no doc", path_text(skip.data(), "doc") == "")

    var fault = one_get(" missing='fault'")
    fault.run()
    var missing = List[EffectPart]()
    missing.append(value_part("found", "false"))
    fault.resume_effect(EffectResult.from_parts(missing^))
    t.check("missing=fault faults", fault.status == STATUS_FAULTED)
    t.check("missing base code native", fault.fault_code() == "native")
    t.check("missing subcode", fault.fault.subcode == "missing")
    t.check("missing message", fault.fault.message == "document not found")

    var integrity = one_get()
    integrity.run()
    integrity.resume_effect(EffectResult.from_value(Value.from_text("plain")))
    t.check("plain result faults", integrity.status == STATUS_FAULTED)
    t.check("plain result base code native", integrity.fault_code() == "native")
    t.check("plain result subcode integrity", integrity.fault.subcode == "integrity")

    var no_doc = one_get()
    no_doc.run()
    var found_only = List[EffectPart]()
    found_only.append(value_part("found", "true"))
    no_doc.resume_effect(EffectResult.from_parts(found_only^))
    t.check("found without doc faults", no_doc.status == STATUS_FAULTED)
    t.check("found without doc subcode", no_doc.fault.subcode == "integrity")

    var bad_into = False
    try:
        _ = Machine(
            XMLform.parse(
                "<workflow name='db' version='1'><GET_DOCUMENT>"
                "<DOC><TEXT>customer</TEXT></DOC>"
                "<KEY><TEXT>c1</TEXT></KEY>"
                "</GET_DOCUMENT></workflow>"
            ),
            XMLform("data"),
            db_registry(),
        )
    except e:
        bad_into = String(e).find("missing 'into'") >= 0
    t.check("validate requires into", bad_into)

    var bad_key = False
    try:
        _ = Machine(
            XMLform.parse(
                "<workflow name='db' version='1'><GET_DOCUMENT into='x'>"
                "<DOC><TEXT>customer</TEXT></DOC>"
                "</GET_DOCUMENT></workflow>"
            ),
            XMLform("data"),
            db_registry(),
        )
    except e:
        bad_key = String(e).find("needs <KEY>") >= 0
    t.check("validate requires KEY", bad_key)

    var bad_missing = False
    try:
        _ = Machine(
            XMLform.parse(
                "<workflow name='db' version='1'><GET_DOCUMENT into='x' missing='maybe'>"
                "<DOC><TEXT>customer</TEXT></DOC>"
                "<KEY><TEXT>c1</TEXT></KEY>"
                "</GET_DOCUMENT></workflow>"
            ),
            XMLform("data"),
            db_registry(),
        )
    except e:
        bad_missing = String(e).find("bad 'missing'") >= 0
    t.check("validate rejects bad missing", bad_missing)

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_extension_db failed")
