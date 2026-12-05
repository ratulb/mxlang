from mxtree import XMLform
from .common import (
    DOC_RULES,
    FR_GRAPH,
    SIG_BREAK,
    SIG_CALL,
    SIG_CONTINUE,
    SIG_ENTER,
    SIG_FOREACH,
    SIG_FOR,
    SIG_HALT,
    SIG_NEXT,
    SIG_RETURN,
    SIG_TRANSITION,
    SIG_TRY,
    SIG_WHILE,
    as_optional,
    data_limits,
    fail,
    x_attr,
    x_child,
    x_tag,
    x_text,
)
from .grammar import need_clause
from .invokables import caps_allows
from .paths import (
    child_by_tag,
    get_path,
    parse_path,
    replace_path_contents,
    resolve_write,
    set_path,
)
from .registry import MachineCtx, Control


def do_seq(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var s = Control(SIG_ENTER)
    s.block = node.copy()
    s.doc = ctx.eval_doc
    return s^


def do_set(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var value = ctx.eval(x_child(node, 0))
    ctx.write_text(x_attr(node, "path", ""), value.canonical())
    return Control(SIG_NEXT)


def do_print(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var value = ctx.eval(x_child(node, 0))
    var text = value.canonical()
    ctx.output.append(text)
    ctx.output_bytes += text.byte_length()
    if ctx.output_bytes > ctx.limits.max_output_bytes:
        fail("limit", "output limit exceeded", as_optional(node), ctx.steps)
    return Control(SIG_NEXT)


def do_if(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var cond = ctx.eval_bool(x_child(node, 0))
    var block: XMLform
    if cond:
        block = need_clause(node, "THEN")
    else:
        var els = child_by_tag(node, "ELSE")
        if not els:
            return Control(SIG_NEXT)
        block = els.value().copy()
    var s = Control(SIG_ENTER)
    s.block = block.copy()
    s.doc = ctx.eval_doc
    return s^


def do_while(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var body = need_clause(node, "BODY")
    if not ctx.eval_bool(x_child(node, 0)):
        return Control(SIG_NEXT)
    var s = Control(SIG_WHILE)
    s.block = body.copy()
    s.owner = node.copy()
    s.doc = ctx.eval_doc
    return s^


def do_for(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var frm = need_clause(node, "FROM")
    var to = need_clause(node, "TO")
    var body = need_clause(node, "BODY")
    var lo = ctx.eval_int(x_child(frm, 0))
    var hi = ctx.eval_int(x_child(to, 0))
    if lo > hi:
        return Control(SIG_NEXT)
    var name = x_attr(node, "var", "")
    ctx.write_text(name, String(lo))
    var s = Control(SIG_FOR)
    s.block = body.copy()
    s.owner = node.copy()
    s.doc = ctx.eval_doc
    s.counter = lo
    s.end = hi
    s.var_name = name
    return s^


def do_foreach(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var source_path = x_attr(node, "path", "")
    var source = ctx.read(source_path)
    if not source:
        fail("path", "undefined path '" + source_path + "'", as_optional(node), ctx.steps)
    var snapshot = source.value().clone()
    var count = len(snapshot)
    if count == 0:
        return Control(SIG_NEXT)
    ctx.charge(snapshot.subtree_node_count())
    var name = x_attr(node, "var", "")
    ctx.replace_contents(name, snapshot.child(0))
    var s = Control(SIG_FOREACH)
    s.block = need_clause(node, "BODY").copy()
    s.owner = node.copy()
    s.doc = ctx.eval_doc
    s.counter = 0
    s.end = count - 1
    s.var_name = name
    s.local_data = snapshot.copy()
    return s^


def do_copy(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var from_path = x_attr(node, "from", "")
    var source = ctx.read(from_path)
    if not source:
        fail("path", "undefined path '" + from_path + "'", as_optional(node), ctx.steps)
    var tree = source.value().clone()
    ctx.charge(tree.subtree_node_count())
    var rename = x_attr(node, "as", "")
    if rename.byte_length() > 0:
        _ = tree.setTag(rename)
    var target = ctx.resolve(x_attr(node, "to", ""))
    _ = target.appendChild(tree)
    return Control(SIG_NEXT)


def do_append(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var value = ctx.eval(x_child(node, 0)).canonical()
    var target = ctx.resolve(x_attr(node, "path", ""))
    var child = target.addElement(x_attr(node, "tag", ""))
    _ = child.setText(value)
    return Control(SIG_NEXT)


def do_remove(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var path = x_attr(node, "path", "")
    var target = ctx.read(path)
    if not target:
        fail("path", "undefined path '" + path + "'", as_optional(node), ctx.steps)
    var parent = target.value().parent()
    if not parent:
        fail("path", "cannot remove root '" + path + "'", as_optional(node), ctx.steps)
    _ = parent.value().removeChild(target.value())
    return Control(SIG_NEXT)


def do_split(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var expr_node = Optional[XMLform]()
    for child in node.children():
        if x_tag(child) != "SEP":
            expr_node = Optional[XMLform](child.copy())
            break
    if not expr_node:
        fail("static", "SPLIT needs an expression", as_optional(node), ctx.steps)
    var text = ctx.eval(expr_node.value()).canonical()
    var sep = x_attr(node, "sep", "")
    var sep_node = child_by_tag(node, "SEP")
    if sep_node:
        sep = ctx.eval(x_child(sep_node.value(), 0)).canonical()
    if sep.byte_length() == 0:
        fail("type", "empty split separator", as_optional(node), ctx.steps)
    var tag = x_attr(node, "tag", "item")
    if tag.byte_length() == 0:
        tag = String("item")
    var target = ctx.resolve(x_attr(node, "into", ""))
    _ = target.removeChildren()
    var parts = text.split(sep)
    ctx.charge(len(parts))
    for part in parts:
        var item = target.addElement(tag)
        _ = item.setText(String(part))
    return Control(SIG_NEXT)


def do_fail(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var code = ctx.eval(x_child(node, 0)).canonical()
    var message = ctx.eval(x_child(node, 1)).canonical()
    fail(code, message, as_optional(node), ctx.steps)
    return Control(SIG_NEXT)


def do_try(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var s = Control(SIG_TRY)
    s.block = need_clause(node, "BODY").copy()
    s.owner = node.copy()
    s.doc = ctx.eval_doc
    return s^


def signal_handler[kind: Int](mut ctx: MachineCtx, node: XMLform) raises -> Control:
    _ = ctx
    _ = node
    return Control(kind)


def do_return(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var s = Control(SIG_RETURN)
    s.result_written = True
    var from_path = x_attr(node, "from", "")
    if from_path.byte_length() > 0:
        s.result_path = from_path
        return s^
    if len(node) == 1:
        s.value = ctx.eval(x_child(node, 0))
        s.has_value = True
    return s^


def do_call(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var name = x_attr(node, "rule", "")
    if name not in ctx.rule_defs:
        fail("rule", "unknown rule '" + name + "'", as_optional(node), ctx.steps)
    var rule = ctx.rule_defs[name].copy()
    var local = XMLform("params")
    for arg in node.children():
        var arg_name = x_attr(arg, "name", "")
        var value = ctx.eval(x_child(arg, 0))
        _ = local.addElement(arg_name).setText(value.canonical())
    var in_path = x_attr(node, "in", "")
    var input_doc = XMLform("in")
    if in_path.byte_length() > 0:
        var found = ctx.read(in_path)
        if not found:
            fail("path", "undefined path '" + in_path + "'", as_optional(node), ctx.steps)
        input_doc = found.value().clone()
        ctx.charge(input_doc.subtree_node_count())
        if input_doc.toString().byte_length() > ctx.limits.max_output_bytes:
            fail("limit", "output limit exceeded", Optional[XMLform](), ctx.steps)
    var into = x_attr(node, "into", "")
    if ctx.call_depth >= ctx.limits.max_call_depth:
        fail("depth", "call depth exceeded", as_optional(node), ctx.steps)
    var s = Control(SIG_CALL)
    s.block = rule.copy()
    s.doc = DOC_RULES
    s.local_data = local.copy()
    s.caller_data = ctx.data.copy()
    s.input_doc = input_doc.copy()
    s.into_path = into
    return s^


def do_next(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    _ = ctx
    var s = Control(SIG_TRANSITION)
    s.target = x_attr(node, "node", "")
    return s^


def do_send(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var request = XMLform("message")
    _ = request.setAttribute("to", x_attr(node, "to", ""))
    _ = request.setAttribute("type", x_attr(node, "type", ""))
    if node.hasAttribute("corr"):
        _ = request.setAttribute("corr", x_attr(node, "corr", ""))
    var payload = request.addElement("payload")
    _ = payload.setText(ctx.eval(x_child(node, 0)).canonical())
    ctx.yield_effect(request, "")
    return Control(SIG_NEXT)


def xml_unescape(text: String) raises -> String:
    var out = text
    out = out.replace("&lt;", "<")
    out = out.replace("&gt;", ">")
    out = out.replace("&quot;", "\"")
    out = out.replace("&apos;", "'")
    out = out.replace("&amp;", "&")
    return out


def parse_invoke_payload(text: String, node: XMLform, steps: Int) raises -> XMLform:
    try:
        var source = text
        if source.startswith("&amp;lt;"):
            source = xml_unescape(xml_unescape(source))
        elif source.startswith("&lt;"):
            source = xml_unescape(source)
        return XMLform.parse(source.copy(), data_limits())
    except:
        fail(
            "type",
            "invoke payload is not a single XML document",
            as_optional(node),
            steps,
        )
        raise Error("unreachable")


def do_invoke_static(mut ctx: MachineCtx, node: XMLform) raises -> Control:
    var name = x_attr(node, "name", "")
    var into = x_attr(node, "into", "")
    var tool = -1
    try:
        tool = ctx.registry[].invokable.bind(name)
    except:
        fail("static", "unknown invokable '" + name + "'", as_optional(node), ctx.steps)
    var required = ctx.registry[].invokable.caps(tool)
    if not caps_allows(required, ctx.registry[].allowed_caps):
        fail("denied", "invokable '" + name + "' is not allowed", as_optional(node), ctx.steps)
    var from_path = x_attr(node, "from", "")
    var input_doc: XMLform
    if from_path.byte_length() != 0:
        var found = ctx.read(from_path)
        if not found:
            fail("path", "undefined path '" + from_path + "'", as_optional(node), ctx.steps)
        input_doc = found.value().clone()
        ctx.charge(input_doc.subtree_node_count())
    else:
        var text = ctx.eval(x_child(node, 0)).canonical()
        input_doc = parse_invoke_payload(text, node, ctx.steps)
        ctx.charge(input_doc.subtree_node_count())
    var request = XMLform("invoke")
    _ = request.setAttribute("id", String(tool))
    _ = request.setAttribute("name", name)
    var body = request.addElement("in")
    _ = body.setText(input_doc.toString())
    ctx.yield_effect(request, into)
    return Control(SIG_NEXT)
