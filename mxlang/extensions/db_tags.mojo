# `mxlang::extensions::DbTags`: DB provider tag set (extension, not kernel).
#
# The provider owns its tags, its capability bits, and its fault subcodes. It
# reaches runtime state only through `TagCtx`: an effect request leaves the
# machine and the host resolves it. No store, no context handle, no kernel edit.
#
# Covered statements (the host-facing request shapes are stable):
#
#   <GET_DOCUMENT into= found_into= rev_into= missing=>
#     <DOC>expr</DOC><KEY>expr</KEY>
#   </GET_DOCUMENT>
#   <SCAN into= bodies=><DOC>expr</DOC><LIMIT>expr</LIMIT><AFTER>?</SCAN>
#   <REFERRERS into= via=><DOC>expr</DOC><KEY>expr</KEY><LIMIT>expr</LIMIT><AFTER>?</REFERRERS>
#   <PUT_DOCUMENT blind=><EXPECT_REV>expr</EXPECT_REV><DOC>expr</DOC><FROM/></PUT_DOCUMENT>
#   <TXN><PUT><DOC/><EXPECT_REV/><FROM/></PUT><DEL><DOC/><KEY/><EXPECT_REV?/></DEL></TXN>
#   <CONV_OPEN into=><DOC/><CONV/><ACTOR/><PARENT?/><FORK_SEQ?/></CONV_OPEN>
#   <APPEND_MSG into=><DOC/><CONV/><MSG_SEQ/><STEP/><ROLE/>...<CONTENT/>|<REF/>...</APPEND_MSG>
#   <READ_RANGE into=><DOC/><CONV/><FROM/><TO/></READ_RANGE>
#   <CHAIN_HEAD into=><DOC/><CONV/><SEQ/></CHAIN_HEAD>
from mxtree import XMLform

from ..activation import Activation
from ..capability import Capability, CapabilitySet
from ..common import x_attr, x_child, x_count, x_tag, x_text
from ..directive import DIRECTIVE_DONE, DIRECTIVE_YIELD, Directive
from ..effect_result import EffectPart
from ..op_spec import OpSpec
from ..paths import replace_root_contents
from ..registry import Registry
from ..tag_ctx import TagCtx


# Extension-owned capability names. The provider declares names; bits are
# assigned only when the embedding registry freezes.
comptime DB_READ_NAME = "db-read"
comptime DB_WRITE_NAME = "db-write"
comptime DB_EFFECT = "db"

# Extension-owned fault subcodes. The base code is always `native`.
comptime DB_SUBCODE_MISSING = "missing"
comptime DB_SUBCODE_INTEGRITY = "integrity"

comptime MISSING_SKIP = "skip"
comptime MISSING_FAULT = "fault"


def db_capabilities() raises -> CapabilitySet:
    var caps = CapabilitySet()
    caps.add(Capability(DB_READ_NAME))
    caps.add(Capability(DB_WRITE_NAME))
    return caps^


def db_fault(subcode: String, message: String) raises:
    raise Error("native: " + subcode + ": " + message)


def _require_cap(ctx: TagCtx, name: String) raises:
    if not ctx.allowed_caps.allows_name(name):
        raise Error("denied: capability '" + name + "' not granted")


def _require_db_read(ctx: TagCtx) raises:
    _require_cap(ctx, DB_READ_NAME)


def _require_db_write(ctx: TagCtx) raises:
    _require_cap(ctx, DB_WRITE_NAME)


def _wrapped(node: XMLform, tag: String) raises -> XMLform:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == tag:
            return child
    raise Error("static: <" + x_tag(node) + "> needs <" + tag + ">")


def _child_expr(node: XMLform, name: String) raises -> Optional[XMLform]:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == name:
            if x_count(child) > 0:
                return Optional[XMLform](x_child(child, 0))
            return Optional[XMLform]()
    return Optional[XMLform]()


def _child_text(node: XMLform, name: String) raises -> String:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == name:
            return x_text(child)
    raise Error("static: <" + x_tag(node) + "> missing <" + name + ">")


def _eval_child(mut ctx: TagCtx, node: XMLform, name: String) raises -> String:
    var expr = _child_expr(node, name)
    if expr:
        return ctx.eval(expr.value()).canonical()
    return _child_text(node, name)


def _eval_one(mut ctx: TagCtx, wrapper: XMLform, what: String) raises -> String:
    if x_count(wrapper) != 1:
        raise Error("state: <" + what + "> needs one expression")
    return ctx.eval(x_child(wrapper, 0)).canonical()


def _db_request(op: String, doc: String) raises -> XMLform:
    var req = XMLform("db")
    _ = req.setAttribute("op", op)
    _ = req.setAttribute("doc", doc)
    return req^


def _add_text(mut req: XMLform, tag: String, text: String) raises:
    var child = req.addElement(tag)
    _ = child.setText(text)


def _write_value(mut ctx: TagCtx, path: String, text: String) raises:
    if path.byte_length() == 0:
        return
    var box = XMLform("v")
    _ = box.setText(text)
    ctx.write(path, box)


def _write_tree(mut ctx: TagCtx, path: String, tree: XMLform) raises:
    if path.byte_length() == 0:
        return
    ctx.write(path, tree.clone())


def _write_target(mut ctx: TagCtx, path: String, tree: XMLform) raises:
    # A part name is a root-relative path. `$this` is the data root; other
    # roots are not writable from a DB result.
    var target = path
    if target == "$this":
        replace_root_contents(ctx.data, tree)
        return
    if target.startswith("$this/"):
        var rest = String(target[byte=6:target.byte_length()])
        target = rest
    if target.startswith("$in") or target.startswith("$msg"):
        raise Error("static: root is read-only: '" + path + "'")
    ctx.write(target, tree)


def _write_part(mut ctx: TagCtx, part: EffectPart) raises:
    if part.is_tree():
        _write_target(ctx, part.name, part.tree.value().copy())
    else:
        var box = XMLform("v")
        _ = box.setText(part.value.canonical())
        _write_target(ctx, part.name, box)


# ---- GET_DOCUMENT ---------------------------------------------------------

def db_get_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(DB_EFFECT)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: GET_DOCUMENT missing 'into'")
    var missing = x_attr(node, "missing", MISSING_SKIP)
    if missing != MISSING_SKIP and missing != MISSING_FAULT:
        raise Error("static: GET_DOCUMENT bad 'missing'")
    var doc = _wrapped(node, "DOC")
    var key = _wrapped(node, "KEY")
    if x_count(doc) != 1:
        raise Error("static: <DOC> needs one expression")
    if x_count(key) != 1:
        raise Error("static: <KEY> needs one expression")
    for i in range(x_count(node)):
        var tag = x_tag(x_child(node, i))
        if tag != "DOC" and tag != "KEY":
            raise Error("static: unexpected <" + tag + "> in <GET_DOCUMENT>")


def db_get_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_read(ctx)
    var doc = _eval_one(ctx, _wrapped(node, "DOC"), "DOC")
    var key = _eval_one(ctx, _wrapped(node, "KEY"), "KEY")
    var request = _db_request("get", doc)
    _ = request.setAttribute("into", x_attr(node, "into", ""))
    var found_into = x_attr(node, "found_into", "")
    if found_into.byte_length() > 0:
        _ = request.setAttribute("found_into", found_into)
    var rev_into = x_attr(node, "rev_into", "")
    if rev_into.byte_length() > 0:
        _ = request.setAttribute("rev_into", rev_into)
    var missing = x_attr(node, "missing", "")
    if missing.byte_length() > 0:
        _ = request.setAttribute("missing", missing)
    _add_text(request, "key", key)
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_get_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var result = ctx.result()
    if not result.has_parts():
        raise Error(
            "native: " + DB_SUBCODE_INTEGRITY + ": GET_DOCUMENT expected named parts"
        )
    var found = String("true")
    var found_part = result.part("found")
    if not found_part:
        for part in result.parts:
            if part.name == x_attr(node, "found_into", ""):
                found_part = Optional[EffectPart](part.copy())
    if found_part:
        found = found_part.value().value.canonical()
    var rev_part = result.part("rev")
    if not rev_part:
        for part in result.parts:
            if part.name == x_attr(node, "rev_into", ""):
                rev_part = Optional[EffectPart](part.copy())
    _write_value(ctx, x_attr(node, "found_into", ""), found)
    if rev_part:
        _write_value(
            ctx,
            x_attr(node, "rev_into", ""),
            rev_part.value().value.canonical(),
        )
    if found == "false":
        if x_attr(node, "missing", MISSING_SKIP) == MISSING_FAULT:
            db_fault(DB_SUBCODE_MISSING, "document not found")
        var into = x_attr(node, "into", "")
        if into.byte_length() > 0:
            _write_tree(ctx, into, XMLform("missing"))
        return Directive(DIRECTIVE_DONE)
    var doc_part = result.part("doc")
    if not doc_part:
        for part in result.parts:
            if part.name == x_attr(node, "into", ""):
                doc_part = Optional[EffectPart](part.copy())
    if not doc_part:
        raise Error(
            "native: " + DB_SUBCODE_INTEGRITY + ": GET_DOCUMENT result has no 'doc' part"
        )
    if doc_part.value().is_tree():
        _write_tree(
            ctx, x_attr(node, "into", ""), doc_part.value().tree.value().copy()
        )
    else:
        _write_value(
            ctx,
            x_attr(node, "into", ""),
            doc_part.value().value.canonical(),
        )
    return Directive(DIRECTIVE_DONE)


# ---- SCAN / REFERRERS -----------------------------------------------------

def _page_validate(mut ctx: TagCtx, node: XMLform, tag: String, needs_key: Bool) raises:
    _ = ctx.effect_kind(DB_EFFECT)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: " + tag + " missing 'into'")
    _ = _wrapped(node, "DOC")
    _ = _wrapped(node, "LIMIT")
    if needs_key:
        _ = _wrapped(node, "KEY")
    for i in range(x_count(node)):
        var child_tag = x_tag(x_child(node, i))
        var allowed = (
            child_tag == "DOC"
            or child_tag == "LIMIT"
            or child_tag == "AFTER"
            or (needs_key and child_tag == "KEY")
        )
        if not allowed:
            raise Error("static: unexpected <" + child_tag + "> in <" + tag + ">")


def db_scan_validate(mut ctx: TagCtx, node: XMLform) raises:
    _page_validate(ctx, node, "SCAN", False)
    if node.hasAttribute("bodies"):
        var bodies = x_attr(node, "bodies", "")
        if bodies != "true" and bodies != "false":
            raise Error("static: SCAN bodies must be 'true' or 'false'")


def db_ref_validate(mut ctx: TagCtx, node: XMLform) raises:
    _page_validate(ctx, node, "REFERRERS", True)
    if node.hasAttribute("via"):
        var via = x_attr(node, "via", "")
        if via.byte_length() == 0:
            raise Error("static: bad db link ''")


def _add_after(mut ctx: TagCtx, mut request: XMLform, node: XMLform) raises:
    var after = _child_expr(node, "AFTER")
    if after:
        _add_text(request, "after", ctx.eval(after.value()).canonical())
        return
    for i in range(x_count(node)):
        if x_tag(x_child(node, i)) == "AFTER":
            _add_text(request, "after", _child_text(node, "AFTER"))
            return


def _scan_exec(mut ctx: TagCtx, node: XMLform, op: String) raises -> Directive:
    _require_db_read(ctx)
    var doc = _eval_child(ctx, node, "DOC")
    var limit = _eval_child(ctx, node, "LIMIT")
    var request = _db_request(op, doc)
    _ = request.setAttribute("into", x_attr(node, "into", ""))
    if op == "referrers":
        _ = request.setAttribute("via", x_attr(node, "via", ""))
        _add_text(request, "key", _eval_child(ctx, node, "KEY"))
    else:
        _ = request.setAttribute("bodies", x_attr(node, "bodies", "true"))
    _add_text(request, "limit", limit)
    _add_after(ctx, request, node)
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_scan_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _scan_exec(ctx, node, "scan")


def db_ref_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _scan_exec(ctx, node, "referrers")


def _page_resume(mut ctx: TagCtx, node: XMLform) raises -> Directive:
    var result = ctx.result()
    if result.has_parts():
        for part in result.parts:
            _write_part(ctx, part.copy())
    else:
        var into = x_attr(node, "into", "")
        if into.byte_length() > 0 and result.is_tree():
            _write_tree(ctx, into, result.tree.value().copy())
        else:
            _write_value(ctx, into, result.canonical())
    return Directive(DIRECTIVE_DONE)


def db_scan_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _page_resume(ctx, node)


def db_ref_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _page_resume(ctx, node)


# ---- PUT_DOCUMENT / TXN ---------------------------------------------------

def _body_from(mut ctx: TagCtx, node: XMLform) raises -> String:
    var expr = _child_expr(node, "FROM")
    if expr:
        return ctx.eval(expr.value()).canonical()
    return _child_text(node, "FROM")


def db_put_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(DB_EFFECT)
    _ = _wrapped(node, "DOC")
    _ = _wrapped(node, "EXPECT_REV")
    var has_from = False
    for i in range(x_count(node)):
        if x_tag(x_child(node, i)) == "FROM":
            has_from = True
    if not has_from:
        raise Error("static: PUT_DOCUMENT needs a <FROM> child")
    if node.hasAttribute("blind"):
        var blind = x_attr(node, "blind", "")
        if blind != "true" and blind != "false":
            raise Error("static: PUT_DOCUMENT blind must be 'true' or 'false'")


def db_put_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_write(ctx)
    var request = _db_request("put", _eval_child(ctx, node, "DOC"))
    _ = request.setAttribute("into", "$this")
    _add_text(request, "expect_rev", _eval_child(ctx, node, "EXPECT_REV"))
    if node.hasAttribute("blind"):
        _ = request.setAttribute("blind", x_attr(node, "blind", "false"))
    _add_text(request, "body", _body_from(ctx, node))
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def _write_this_result(mut ctx: TagCtx) raises:
    var result = ctx.result()
    if result.has_parts():
        for part in result.parts:
            _write_part(ctx, part.copy())
        return
    # A value result targets the data root (`into='$this'`): set its text and
    # keep the existing children, like the bundled engine's scalar write.
    _ = ctx.data.setText(result.canonical())


def db_put_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _ = node
    _write_this_result(ctx)
    return Directive(DIRECTIVE_DONE)


def db_txn_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx.effect_kind(DB_EFFECT)
    var ops = 0
    for i in range(x_count(node)):
        var child = x_child(node, i)
        var tag = x_tag(child)
        if tag == "PUT":
            _ = _wrapped(child, "DOC")
            _ = _wrapped(child, "EXPECT_REV")
            _ = _wrapped(child, "FROM")
            ops += 1
        elif tag == "DEL":
            _ = _wrapped(child, "DOC")
            _ = _wrapped(child, "KEY")
            ops += 1
    if ops == 0:
        raise Error("static: TXN needs at least one <PUT> or <DEL>")


def db_txn_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_write(ctx)
    var request = _db_request("txn", "")
    _ = request.setAttribute("into", "$this")
    for i in range(x_count(node)):
        var child = x_child(node, i)
        var tag = x_tag(child)
        if tag != "PUT" and tag != "DEL":
            continue
        var op = request.addElement(tag.lower())
        _ = op.setAttribute("doc", _eval_child(ctx, child, "DOC"))
        if tag == "PUT":
            _add_text(op, "expect_rev", _eval_child(ctx, child, "EXPECT_REV"))
            _add_text(op, "body", _body_from(ctx, child))
        else:
            _add_text(op, "key", _eval_child(ctx, child, "KEY"))
            var expect_rev = _child_expr(child, "EXPECT_REV")
            if expect_rev:
                _add_text(
                    op, "expect_rev", ctx.eval(expect_rev.value()).canonical()
                )
            else:
                for j in range(x_count(child)):
                    if x_tag(x_child(child, j)) == "EXPECT_REV":
                        _add_text(op, "expect_rev", _child_text(child, "EXPECT_REV"))
                        break
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_txn_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _ = node
    _write_this_result(ctx)
    return Directive(DIRECTIVE_DONE)


# ---- Transcript: CONV_OPEN / APPEND_MSG / READ_RANGE / CHAIN_HEAD --------


def _opt_eval_one(
    mut ctx: TagCtx, node: XMLform, name: String
) raises -> Optional[String]:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == name:
            return Optional[String](_eval_one(ctx, child, name))
    return Optional[String]()


def _tx_validate(
    mut ctx: TagCtx, node: XMLform, tag: String, allowed: List[String]
) raises:
    _ = ctx.effect_kind(DB_EFFECT)
    for i in range(x_count(node)):
        var child_tag = x_tag(x_child(node, i))
        var ok = False
        for a in allowed:
            if child_tag == a:
                ok = True
        if not ok:
            raise Error("static: unexpected <" + child_tag + "> in <" + tag + ">")


def db_conv_open_validate(mut ctx: TagCtx, node: XMLform) raises:
    var allowed = List[String]()
    allowed.append("DOC")
    allowed.append("CONV")
    allowed.append("ACTOR")
    allowed.append("PARENT")
    allowed.append("FORK_SEQ")
    _tx_validate(ctx, node, "CONV_OPEN", allowed^)
    _ = _wrapped(node, "DOC")
    _ = _wrapped(node, "CONV")
    _ = _wrapped(node, "ACTOR")


def db_conv_open_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_write(ctx)
    var request = _db_request(
        "conv_open", _eval_one(ctx, _wrapped(node, "DOC"), "DOC")
    )
    _ = request.setAttribute("into", x_attr(node, "into", ""))
    _add_text(request, "conv", _eval_one(ctx, _wrapped(node, "CONV"), "CONV"))
    _add_text(request, "actor", _eval_one(ctx, _wrapped(node, "ACTOR"), "ACTOR"))
    var parent = _opt_eval_one(ctx, node, "PARENT")
    if parent:
        _add_text(request, "parent", parent.value())
    var fork_seq = _opt_eval_one(ctx, node, "FORK_SEQ")
    if fork_seq:
        _add_text(request, "fork_seq", fork_seq.value())
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_conv_open_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _page_resume(ctx, node)


def db_append_validate(mut ctx: TagCtx, node: XMLform) raises:
    var allowed = List[String]()
    allowed.append("DOC")
    allowed.append("CONV")
    allowed.append("MSG_SEQ")
    allowed.append("STEP")
    allowed.append("ROLE")
    allowed.append("TOOL_CALL_ID")
    allowed.append("TOOL_NAME")
    allowed.append("CONTENT")
    allowed.append("REF")
    allowed.append("EFFECT")
    allowed.append("ATTEMPT")
    allowed.append("TRIGGER")
    allowed.append("ERROR_CODE")
    _tx_validate(ctx, node, "APPEND_MSG", allowed^)
    _ = _wrapped(node, "DOC")
    _ = _wrapped(node, "CONV")
    _ = _wrapped(node, "MSG_SEQ")
    _ = _wrapped(node, "STEP")
    _ = _wrapped(node, "ROLE")
    var contents = 0
    for i in range(x_count(node)):
        var tag = x_tag(x_child(node, i))
        if tag == "CONTENT" or tag == "REF":
            contents += 1
    if contents != 1:
        raise Error(
            "static: APPEND_MSG needs exactly one of <CONTENT> or <REF>"
        )


def db_append_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_write(ctx)
    var request = _db_request(
        "append", _eval_one(ctx, _wrapped(node, "DOC"), "DOC")
    )
    _ = request.setAttribute("into", x_attr(node, "into", ""))
    _add_text(request, "conv", _eval_one(ctx, _wrapped(node, "CONV"), "CONV"))
    _add_text(
        request, "seq", _eval_one(ctx, _wrapped(node, "MSG_SEQ"), "MSG_SEQ")
    )
    _add_text(request, "step", _eval_one(ctx, _wrapped(node, "STEP"), "STEP"))
    _add_text(request, "role", _eval_one(ctx, _wrapped(node, "ROLE"), "ROLE"))
    var tool_call_id = _opt_eval_one(ctx, node, "TOOL_CALL_ID")
    if tool_call_id:
        _add_text(request, "tool_call_id", tool_call_id.value())
    var tool_name = _opt_eval_one(ctx, node, "TOOL_NAME")
    if tool_name:
        _add_text(request, "tool_name", tool_name.value())
    var text = _opt_eval_one(ctx, node, "CONTENT")
    if text:
        _add_text(request, "content_text", text.value())
    else:
        var bref = _opt_eval_one(ctx, node, "REF")
        if bref:
            _add_text(request, "content_ref", bref.value())
    var effect = _opt_eval_one(ctx, node, "EFFECT")
    if effect:
        _add_text(request, "effect_id", effect.value())
    var attempt = _opt_eval_one(ctx, node, "ATTEMPT")
    if attempt:
        _add_text(request, "attempt", attempt.value())
    var trigger = _opt_eval_one(ctx, node, "TRIGGER")
    if trigger:
        _add_text(request, "trigger_id", trigger.value())
    var error_code = _opt_eval_one(ctx, node, "ERROR_CODE")
    if error_code:
        _add_text(request, "error_code", error_code.value())
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_append_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _page_resume(ctx, node)


def db_read_range_validate(mut ctx: TagCtx, node: XMLform) raises:
    var allowed = List[String]()
    allowed.append("DOC")
    allowed.append("CONV")
    allowed.append("FROM")
    allowed.append("TO")
    _tx_validate(ctx, node, "READ_RANGE", allowed^)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: READ_RANGE missing 'into'")
    _ = _wrapped(node, "DOC")
    _ = _wrapped(node, "CONV")
    _ = _wrapped(node, "FROM")
    _ = _wrapped(node, "TO")


def db_read_range_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_read(ctx)
    var request = _db_request(
        "read_range", _eval_one(ctx, _wrapped(node, "DOC"), "DOC")
    )
    _ = request.setAttribute("into", x_attr(node, "into", ""))
    _add_text(request, "conv", _eval_one(ctx, _wrapped(node, "CONV"), "CONV"))
    _add_text(request, "from", _eval_one(ctx, _wrapped(node, "FROM"), "FROM"))
    _add_text(request, "to", _eval_one(ctx, _wrapped(node, "TO"), "TO"))
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_read_range_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _page_resume(ctx, node)


def db_chain_head_validate(mut ctx: TagCtx, node: XMLform) raises:
    var allowed = List[String]()
    allowed.append("DOC")
    allowed.append("CONV")
    allowed.append("MSG_SEQ")
    _tx_validate(ctx, node, "CHAIN_HEAD", allowed^)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: CHAIN_HEAD missing 'into'")
    _ = _wrapped(node, "DOC")
    _ = _wrapped(node, "CONV")
    _ = _wrapped(node, "MSG_SEQ")


def db_chain_head_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_read(ctx)
    var request = _db_request(
        "chain_head", _eval_one(ctx, _wrapped(node, "DOC"), "DOC")
    )
    _ = request.setAttribute("into", x_attr(node, "into", ""))
    _add_text(request, "conv", _eval_one(ctx, _wrapped(node, "CONV"), "CONV"))
    _add_text(
        request, "seq", _eval_one(ctx, _wrapped(node, "MSG_SEQ"), "MSG_SEQ")
    )
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_chain_head_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _page_resume(ctx, node)


def db_resync_validate(mut ctx: TagCtx, node: XMLform) raises:
    var allowed = List[String]()
    allowed.append("DOC")
    allowed.append("CONV")
    allowed.append("NEXT_SEQ")
    allowed.append("TRIGGER")
    _tx_validate(ctx, node, "RESYNC", allowed^)
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: RESYNC missing 'into'")
    _ = _wrapped(node, "DOC")
    _ = _wrapped(node, "CONV")
    _ = _wrapped(node, "NEXT_SEQ")


def db_resync_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    _require_db_read(ctx)
    var request = _db_request(
        "resync_probe", _eval_one(ctx, _wrapped(node, "DOC"), "DOC")
    )
    _ = request.setAttribute("into", x_attr(node, "into", ""))
    _add_text(request, "conv", _eval_one(ctx, _wrapped(node, "CONV"), "CONV"))
    _add_text(
        request, "next_seq", _eval_one(ctx, _wrapped(node, "NEXT_SEQ"), "NEXT_SEQ")
    )
    var trigger = _opt_eval_one(ctx, node, "TRIGGER")
    if trigger:
        _add_text(request, "trigger_id", trigger.value())
    ctx.emit(ctx.effect_kind(DB_EFFECT), request)
    return Directive(DIRECTIVE_YIELD)


def db_resync_resume(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    return _page_resume(ctx, node)


struct DbTags:
    @staticmethod
    def register(mut reg: Registry) raises:
        reg.set_provider("db", "1")
        reg.register_capabilities(db_capabilities())
        _ = reg.register_effect(DB_EFFECT)
        reg.register_op(
            OpSpec(
                "GET_DOCUMENT",
                "into found_into rev_into missing id",
                "DOC KEY",
                validate=db_get_validate,
                exec=db_get_exec,
                resume=db_get_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "SCAN",
                "into bodies id",
                "DOC LIMIT AFTER?",
                validate=db_scan_validate,
                exec=db_scan_exec,
                resume=db_scan_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "REFERRERS",
                "into via id",
                "DOC KEY LIMIT AFTER?",
                validate=db_ref_validate,
                exec=db_ref_exec,
                resume=db_ref_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "PUT_DOCUMENT",
                "blind id",
                "EXPECT_REV DOC FROM",
                validate=db_put_validate,
                exec=db_put_exec,
                resume=db_put_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "TXN",
                "id",
                "C*",
                validate=db_txn_validate,
                exec=db_txn_exec,
                resume=db_txn_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "CONV_OPEN",
                "into id",
                "DOC CONV ACTOR PARENT? FORK_SEQ?",
                validate=db_conv_open_validate,
                exec=db_conv_open_exec,
                resume=db_conv_open_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "APPEND_MSG",
                "into id",
                "DOC CONV MSG_SEQ STEP ROLE TOOL_CALL_ID? TOOL_NAME? CONTENT? REF? EFFECT? ATTEMPT? TRIGGER? ERROR_CODE?",
                validate=db_append_validate,
                exec=db_append_exec,
                resume=db_append_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "READ_RANGE",
                "into id",
                "DOC CONV FROM TO",
                validate=db_read_range_validate,
                exec=db_read_range_exec,
                resume=db_read_range_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "CHAIN_HEAD",
                "into id",
                "DOC CONV MSG_SEQ",
                validate=db_chain_head_validate,
                exec=db_chain_head_exec,
                resume=db_chain_head_resume,
            )
        )
        reg.register_op(
            OpSpec(
                "RESYNC",
                "into id",
                "DOC CONV NEXT_SEQ TRIGGER?",
                validate=db_resync_validate,
                exec=db_resync_exec,
                resume=db_resync_resume,
            )
        )

    @staticmethod
    def registry() raises -> Registry:
        var reg = Registry()
        DbTags.register(reg)
        return reg^
