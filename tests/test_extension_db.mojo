# M2: one DB tag as an extension/provider (`GET_DOCUMENT`).
from mxtree import XMLform

from mxlang import (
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
    capability_policy,
    embedding_authoring_registry,
    get_path,
    x_attr,
    x_text,
)
from mxlang.extensions import DbTags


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
    reg.allowed_caps = capability_policy("all")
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

    var scan = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<SCAN into='page'><DOC><TEXT>customer</TEXT></DOC>"
            "<LIMIT><NUM>2</NUM></LIMIT></SCAN></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    scan.run()
    t.check("scan parks", scan.status == STATUS_EFFECT)
    var scan_effect = scan.pending_effect.value().copy()
    t.check("scan op", x_attr(scan_effect.payload, "op", "") == "scan")
    t.check("scan into", x_attr(scan_effect.payload, "into", "") == "page")
    t.check("scan bodies default", x_attr(scan_effect.payload, "bodies", "") == "true")
    t.check("scan limit", x_text(scan_effect.payload.child(0)) == "2")
    var scan_parts = List[EffectPart]()
    scan_parts.append(
        tree_part(
            "page",
            XMLform.parse(
                "<page><more>false</more><row key='c1' rev='3'>"
                "<customer><id>c1</id></customer></row></page>"
            ),
        )
    )
    scan.resume_effect(EffectResult.from_parts(scan_parts^))
    t.check("scan done", scan.status == STATUS_DONE)
    t.check("scan wrote page", path_text(scan.data(), "page/more") == "false")
    t.check(
        "scan wrote row",
        x_attr(get_path(scan.data(), "page/row").value(), "key", "") == "c1",
    )

    var refs = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<REFERRERS into='refs' via='owns'><DOC><TEXT>customer</TEXT></DOC>"
            "<KEY><TEXT>c1</TEXT></KEY><LIMIT><NUM>5</NUM></LIMIT>"
            "<AFTER><TEXT>k</TEXT></AFTER></REFERRERS></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    refs.run()
    t.check("referrers parks", refs.status == STATUS_EFFECT)
    var ref_effect = refs.pending_effect.value().copy()
    t.check("referrers op", x_attr(ref_effect.payload, "op", "") == "referrers")
    t.check("referrers via", x_attr(ref_effect.payload, "via", "") == "owns")
    t.check("referrers key", x_text(ref_effect.payload.child(0)) == "c1")
    t.check("referrers limit", x_text(ref_effect.payload.child(1)) == "5")
    t.check("referrers after", x_text(ref_effect.payload.child(2)) == "k")
    var ref_parts = List[EffectPart]()
    ref_parts.append(tree_part("refs", XMLform.parse("<page><more>false</more></page>")))
    refs.resume_effect(EffectResult.from_parts(ref_parts^))
    t.check("referrers done", refs.status == STATUS_DONE)
    t.check("referrers wrote page", path_text(refs.data(), "refs/more") == "false")

    var put = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<PUT_DOCUMENT blind='true'><EXPECT_REV><NUM>4</NUM></EXPECT_REV>"
            "<DOC><TEXT>customer</TEXT></DOC>"
            "<FROM><TEXT>hello</TEXT></FROM></PUT_DOCUMENT></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    put.run()
    t.check("put parks", put.status == STATUS_EFFECT)
    var put_effect = put.pending_effect.value().copy()
    t.check("put op", x_attr(put_effect.payload, "op", "") == "put")
    t.check("put into", x_attr(put_effect.payload, "into", "") == "$this")
    t.check("put blind", x_attr(put_effect.payload, "blind", "") == "true")
    t.check("put expect_rev", x_text(put_effect.payload.child(0)) == "4")
    t.check("put body", x_text(put_effect.payload.child(1)) == "hello")
    var put_parts = List[EffectPart]()
    put_parts.append(value_part("$this/db/rev", "9"))
    put.resume_effect(EffectResult.from_parts(put_parts^))
    t.check("put done", put.status == STATUS_DONE)
    t.check("put wrote rev", path_text(put.data(), "db/rev") == "9")

    var txn = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'><TXN>"
            "<PUT><DOC><TEXT>customer</TEXT></DOC>"
            "<EXPECT_REV><NUM>1</NUM></EXPECT_REV>"
            "<FROM><TEXT>new</TEXT></FROM></PUT>"
            "<DEL><DOC><TEXT>customer</TEXT></DOC><KEY><TEXT>c2</TEXT></KEY>"
            "<EXPECT_REV><NUM>2</NUM></EXPECT_REV></DEL>"
            "</TXN></workflow>"
        ),
        XMLform.parse("<data><keep>1</keep></data>"),
        db_registry(),
    )
    txn.run()
    t.check("txn parks", txn.status == STATUS_EFFECT)
    var txn_effect = txn.pending_effect.value().copy()
    t.check("txn op", x_attr(txn_effect.payload, "op", "") == "txn")
    t.check("txn into", x_attr(txn_effect.payload, "into", "") == "$this")
    t.check("txn put doc", x_attr(txn_effect.payload.child(0), "doc", "") == "customer")
    t.check("txn put expect_rev", x_text(txn_effect.payload.child(0).child(0)) == "1")
    t.check("txn put body", x_text(txn_effect.payload.child(0).child(1)) == "new")
    t.check("txn del doc", x_attr(txn_effect.payload.child(1), "doc", "") == "customer")
    t.check("txn del key", x_text(txn_effect.payload.child(1).child(0)) == "c2")
    txn.resume_effect(EffectResult())
    t.check("txn done", txn.status == STATUS_DONE)
    t.check("txn keeps data children", path_text(txn.data(), "keep") == "1")

    # Transcript tags (step 2): CONV_OPEN / APPEND_MSG / READ_RANGE / CHAIN_HEAD.
    var conv = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<CONV_OPEN into='opened'>"
            "<DOC><TEXT>conv</TEXT></DOC><CONV><TEXT>c1</TEXT></CONV>"
            "<ACTOR><TEXT>chat@0</TEXT></ACTOR>"
            "</CONV_OPEN></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    conv.run()
    t.check("conv_open parks", conv.status == STATUS_EFFECT)
    var conv_effect = conv.pending_effect.value().copy()
    t.check("conv_open op", x_attr(conv_effect.payload, "op", "") == "conv_open")
    t.check("conv_open doc", x_attr(conv_effect.payload, "doc", "") == "conv")
    t.check("conv_open conv", x_text(conv_effect.payload.child(0)) == "c1")
    t.check("conv_open actor", x_text(conv_effect.payload.child(1)) == "chat@0")
    var conv_parts = List[EffectPart]()
    conv_parts.append(value_part("opened", "true"))
    conv.resume_effect(EffectResult.from_parts(conv_parts^))
    t.check("conv_open done", conv.status == STATUS_DONE)
    t.check("conv_open wrote opened", path_text(conv.data(), "opened") == "true")

    var app = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<APPEND_MSG into='st'>"
            "<DOC><TEXT>msg</TEXT></DOC><CONV><TEXT>c1</TEXT></CONV>"
            "<MSG_SEQ><NUM>0</NUM></MSG_SEQ><STEP><NUM>0</NUM></STEP>"
            "<ROLE><TEXT>user</TEXT></ROLE>"
            "<CONTENT><TEXT>hello</TEXT></CONTENT>"
            "<EFFECT><TEXT>fx:1</TEXT></EFFECT><ATTEMPT><NUM>0</NUM></ATTEMPT>"
            "<TRIGGER><TEXT>m-1</TEXT></TRIGGER>"
            "</APPEND_MSG></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    app.run()
    t.check("append parks", app.status == STATUS_EFFECT)
    var app_effect = app.pending_effect.value().copy()
    t.check("append op", x_attr(app_effect.payload, "op", "") == "append")
    t.check("append doc", x_attr(app_effect.payload, "doc", "") == "msg")
    t.check("append conv", x_text(app_effect.payload.child(0)) == "c1")
    t.check("append seq", x_text(app_effect.payload.child(1)) == "0")
    t.check("append role", x_text(app_effect.payload.child(3)) == "user")
    t.check("append text", x_text(app_effect.payload.child(4)) == "hello")
    t.check("append effect", x_text(app_effect.payload.child(5)) == "fx:1")
    t.check("append attempt", x_text(app_effect.payload.child(6)) == "0")
    t.check("append trigger", x_text(app_effect.payload.child(7)) == "m-1")
    var app_parts = List[EffectPart]()
    app_parts.append(value_part("st", "inserted"))
    app.resume_effect(EffectResult.from_parts(app_parts^))
    t.check("append done", app.status == STATUS_DONE)
    t.check("append wrote status", path_text(app.data(), "st") == "inserted")

    var app_ref = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<APPEND_MSG into='st'>"
            "<DOC><TEXT>msg</TEXT></DOC><CONV><TEXT>c1</TEXT></CONV>"
            "<MSG_SEQ><NUM>1</NUM></MSG_SEQ><STEP><NUM>0</NUM></STEP>"
            "<ROLE><TEXT>assistant</TEXT></ROLE>"
            "<REF><TEXT>sha256:abc</TEXT></REF>"
            "</APPEND_MSG></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    app_ref.run()
    t.check("append ref parks", app_ref.status == STATUS_EFFECT)
    var aref_effect = app_ref.pending_effect.value().copy()
    t.check("append ref child", x_text(aref_effect.payload.child(4)) == "sha256:abc")

    var range_m = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<READ_RANGE into='rows'>"
            "<DOC><TEXT>msg</TEXT></DOC><CONV><TEXT>c1</TEXT></CONV>"
            "<FROM><NUM>0</NUM></FROM><TO><NUM>3</NUM></TO>"
            "</READ_RANGE></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    range_m.run()
    t.check("read_range parks", range_m.status == STATUS_EFFECT)
    var range_effect = range_m.pending_effect.value().copy()
    t.check("read_range op", x_attr(range_effect.payload, "op", "") == "read_range")
    t.check("read_range from", x_text(range_effect.payload.child(1)) == "0")
    t.check("read_range to", x_text(range_effect.payload.child(2)) == "3")
    var range_parts = List[EffectPart]()
    range_parts.append(
        tree_part(
            "rows",
            XMLform.parse("<transcript><row><seq>0</seq></row></transcript>"),
        )
    )
    range_m.resume_effect(EffectResult.from_parts(range_parts^))
    t.check("read_range done", range_m.status == STATUS_DONE)
    t.check("read_range wrote rows", path_text(range_m.data(), "rows/row/seq") == "0")

    var head_m = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<CHAIN_HEAD into='head'>"
            "<DOC><TEXT>msg</TEXT></DOC><CONV><TEXT>c1</TEXT></CONV>"
            "<MSG_SEQ><NUM>1</NUM></MSG_SEQ>"
            "</CHAIN_HEAD></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    head_m.run()
    t.check("chain_head parks", head_m.status == STATUS_EFFECT)
    var head_effect = head_m.pending_effect.value().copy()
    t.check("chain_head op", x_attr(head_effect.payload, "op", "") == "chain_head")
    t.check("chain_head seq", x_text(head_effect.payload.child(1)) == "1")
    var head_parts = List[EffectPart]()
    head_parts.append(value_part("head", "sha256:x"))
    head_m.resume_effect(EffectResult.from_parts(head_parts^))
    t.check("chain_head done", head_m.status == STATUS_DONE)
    t.check("chain_head wrote head", path_text(head_m.data(), "head") == "sha256:x")

    var resync_m = Machine(
        XMLform.parse(
            "<workflow name='db' version='1'>"
            "<RESYNC into='rs'>"
            "<DOC><TEXT>msg</TEXT></DOC><CONV><TEXT>c1</TEXT></CONV>"
            "<NEXT_SEQ><NUM>2</NUM></NEXT_SEQ>"
            "<TRIGGER><TEXT>m-9</TEXT></TRIGGER>"
            "</RESYNC></workflow>"
        ),
        XMLform("data"),
        db_registry(),
    )
    resync_m.run()
    t.check("resync parks", resync_m.status == STATUS_EFFECT)
    var resync_effect = resync_m.pending_effect.value().copy()
    t.check("resync op", x_attr(resync_effect.payload, "op", "") == "resync_probe")
    t.check("resync conv", x_text(resync_effect.payload.child(0)) == "c1")
    t.check("resync next_seq", x_text(resync_effect.payload.child(1)) == "2")
    t.check("resync trigger", x_text(resync_effect.payload.child(2)) == "m-9")
    var resync_parts = List[EffectPart]()
    resync_parts.append(value_part("rs/head_seq", "3"))
    resync_parts.append(value_part("rs/foreign_ahead", "true"))
    resync_m.resume_effect(EffectResult.from_parts(resync_parts^))
    t.check("resync done", resync_m.status == STATUS_DONE)
    t.check("resync wrote head", path_text(resync_m.data(), "rs/head_seq") == "3")
    t.check(
        "resync wrote foreign",
        path_text(resync_m.data(), "rs/foreign_ahead") == "true",
    )

    print("total " + String(t.passed) + " passed, " + String(t.failed) + " failed")
    if t.failed > 0:
        raise Error("test_extension_db failed")
