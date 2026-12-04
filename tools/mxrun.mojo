"""Run one workflow program through the pure interpreter.

Usage:
    mxrun program.xml [--data d.xml] [--rules r.xml] [--trace]
                      [--allow pure,read,write,exec,net,none,all] [--root DIR]

Prints one <RESPONSE> XML envelope on stdout. Trace lines go to stderr.
Effects are resolved in-process through the built-in invokable table; there is
no actor, service, database, or network host here.
"""
from std.sys import argv, stderr

from mxtree import XMLform
from mxlang import (
    CAP_ALL,
    CAP_EXEC,
    CAP_IPC,
    CAP_NET,
    CAP_PURE,
    CAP_READ,
    CAP_WRITE,
    DOC_PROGRAM,
    DOC_RULES,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
    Echo,
    EffectResult,
    EnvGet,
    FsExists,
    FsRead,
    FsWrite,
    InvokableTable,
    JsonParse,
    JsonStringify,
    Machine,
    MachineLimits,
    NativeCtx,
    RandInt,
    Value,
    XmlParse,
    XmlSerialize,
    builtin_registry,
    caps_allows,
    data_limits,
    effect_result_from_out,
    invokable_table,
    native_fault_code,
    parse_data_xml,
    replace_root_contents,
    x_attr,
    x_tag,
)


def usage() -> String:
    return String(
        "usage: mxrun program.xml [--data d.xml] [--rules r.xml] [--trace] "
        + "[--allow pure,read,write,exec,net,none,all] [--root DIR]"
    )


def allow_caps(spec: String) raises -> Int:
    if spec == "all":
        return CAP_ALL
    var caps = 0
    for part in spec.split(","):
        var name = String(part).strip()
        if name == "pure":
            caps = caps | CAP_PURE
        elif name == "read":
            caps = caps | CAP_READ
        elif name == "write":
            caps = caps | CAP_WRITE
        elif name == "exec":
            caps = caps | CAP_EXEC
        elif name == "net":
            caps = caps | CAP_NET
        elif name == "ipc":
            caps = caps | CAP_IPC
        elif name == "none":
            continue
        elif name.byte_length() > 0:
            raise Error(String("unknown capability '") + name + "'")
    return caps


def read_text(path: String) raises -> String:
    with open(path, "r") as handle:
        return handle.read()


def native_table() -> InvokableTable:
    return invokable_table[
        XmlParse,
        XmlSerialize,
        FsRead,
        FsWrite,
        FsExists,
        EnvGet,
        RandInt,
        Echo,
        JsonParse,
        JsonStringify,
    ]()


def failure_envelope(code: String, message: String) raises -> String:
    var response = XMLform("RESPONSE")
    _ = response.setAttribute("status", "FAILURE")
    _ = response.setAttribute("corr", "")
    var error = response.addElement("error")
    _ = error.setAttribute("code", code)
    _ = error.setAttribute("message", message)
    return response.toString(pretty=True)


def result_element(machine: Machine) raises -> XMLform:
    var result = XMLform("result")
    replace_root_contents(result, machine.result.copy())
    return result^


def success_envelope(machine: Machine) raises -> String:
    var response = XMLform("RESPONSE")
    _ = response.setAttribute("status", "SUCCESS")
    _ = response.setAttribute("corr", "")
    var meta = response.addElement("meta")
    _ = meta.setAttribute("steps", String(machine.steps))
    _ = meta.setAttribute("expr", String(machine.expr_steps))
    var payload = response.addElement("payload")
    _ = payload.appendChild(result_element(machine))
    return response.toString(pretty=True)


def fault_envelope(machine: Machine) raises -> String:
    var line = 0
    var col = 0
    var tag = String("")
    if machine.fault.node:
        var node = machine.fault.node.value()
        var pos = node.position()
        if pos:
            line = pos.value()[0]
            col = pos.value()[1]
        tag = x_tag(node)
    var response = XMLform("RESPONSE")
    _ = response.setAttribute("status", "FAILURE")
    _ = response.setAttribute("corr", "")
    var error = response.addElement("error")
    _ = error.setAttribute("code", machine.fault.code)
    _ = error.setAttribute("message", machine.fault.message)
    _ = error.setAttribute("line", String(line))
    _ = error.setAttribute("col", String(col))
    _ = error.setAttribute("tag", tag)
    return response.toString(pretty=True)


def trace_current(machine: Machine) raises:
    if len(machine.stack) == 0:
        print(String("step ") + String(machine.steps) + "  <none>", file=stderr)
        return
    var frame = machine.stack[len(machine.stack) - 1].copy()
    if frame.cursor < 0:
        print(String("step ") + String(machine.steps) + "  <none>", file=stderr)
        return
    var node: XMLform
    if frame.doc == DOC_PROGRAM:
        node = machine.program_ref[].program.tree.nodeById(frame.cursor)
    elif frame.doc == DOC_RULES and machine.program_ref[].rules:
        node = machine.program_ref[].rules.value().tree.nodeById(frame.cursor)
    else:
        print(String("step ") + String(machine.steps) + "  <none>", file=stderr)
        return
    var line = 0
    var col = 0
    var pos = node.position()
    if pos:
        line = pos.value()[0]
        col = pos.value()[1]
    var id = x_attr(node, "id", "")
    var node_text = String("<") + x_tag(node)
    if id.byte_length() > 0:
        node_text = node_text + " id=" + id
    node_text = node_text + ">"
    print(
        String("step ")
        + String(machine.steps)
        + "  "
        + String(line)
        + ":"
        + String(col)
        + "  "
        + node_text,
        file=stderr,
    )


def resolve_effect(
    mut machine: Machine,
    table: InvokableTable,
    caps: Int,
    ctx: NativeCtx,
) raises:
    var request = machine.pending_effect.value().request.copy()
    var tag = x_tag(request)
    if tag == "message":
        machine.resume(EffectResult.from_value(Value.from_text("fixture")))
        return
    if tag != "invoke":
        machine.resume_fault("state", "unsupported effect request")
        return
    var tool = atol(x_attr(request, "id", "-1"))
    if not caps_allows(table.caps(tool), caps):
        machine.resume_fault("denied", "invoke capability not allowed")
        return
    var input = XMLform("in")
    var found_input = False
    for child in request.children():
        if x_tag(child) == "in":
            found_input = True
            try:
                input = XMLform.parse(child.text().copy(), data_limits())
            except:
                machine.resume_fault(
                    "type", "invoke input is not a single XML document"
                )
                return
    if not found_input:
        machine.resume_fault("type", "invoke input is missing")
        return
    var output = XMLform("out")
    try:
        table.invoke(tool, input, output, ctx.copy())
        machine.resume(effect_result_from_out(output))
    except e:
        var message = String(e)
        machine.resume_fault(native_fault_code(message), message)


def run_case(
    program_xml: String,
    data_xml: String,
    rules_xml: String,
    caps: Int,
    trace: Bool,
    ctx: NativeCtx,
) raises -> Tuple[String, Bool]:
    try:
        var data = parse_data_xml(data_xml)
        var rules = Optional[XMLform]()
        if rules_xml.byte_length() > 0:
            rules = XMLform.parse(rules_xml)
        var table = native_table()
        var registry = builtin_registry(table, caps)
        var machine = Machine(
            XMLform.parse(program_xml),
            data,
            rules,
            MachineLimits(),
            registry^,
        )
        while machine.status == STATUS_RUNNING or machine.status == STATUS_EFFECT:
            if trace:
                trace_current(machine)
            if machine.status == STATUS_EFFECT:
                resolve_effect(machine, table, caps, ctx.copy())
            else:
                _ = machine.step()
        if machine.status == STATUS_DONE:
            return success_envelope(machine), False
        if machine.status == STATUS_FAULTED:
            return fault_envelope(machine), True
        var code = String("state")
        var message = String("workflow stopped without completing")
        if machine.status == STATUS_SUSPENDED:
            code = String("budget")
            message = String("fuel exhausted")
        elif machine.status == STATUS_EFFECT:
            message = String("workflow parked on an unresolved effect")
        var response = XMLform("RESPONSE")
        _ = response.setAttribute("status", "FAILURE")
        _ = response.setAttribute("corr", "")
        var error = response.addElement("error")
        _ = error.setAttribute("code", code)
        _ = error.setAttribute("message", message)
        return response.toString(pretty=True), True
    except e:
        return failure_envelope("static", String(e)), True


def main() raises:
    var args = argv()
    if len(args) < 2:
        raise Error(usage())
    var program_path = String(args[1])
    var data_path = String("")
    var rules_path = String("")
    var allow = String("pure")
    var root = String(".")
    var trace = False
    var i = 2
    while i < len(args):
        var arg = String(args[i])
        if arg == "--trace":
            trace = True
            i += 1
        elif arg == "--data":
            if i + 1 >= len(args):
                raise Error(usage())
            data_path = String(args[i + 1])
            i += 2
        elif arg == "--rules":
            if i + 1 >= len(args):
                raise Error(usage())
            rules_path = String(args[i + 1])
            i += 2
        elif arg == "--allow":
            if i + 1 >= len(args):
                raise Error(usage())
            allow = String(args[i + 1])
            i += 2
        elif arg == "--root":
            if i + 1 >= len(args):
                raise Error(usage())
            root = String(args[i + 1])
            i += 2
        else:
            raise Error(String("unknown argument '") + arg + "': " + usage())
    var program_xml = read_text(program_path)
    var data_xml = String("<data/>")
    if data_path.byte_length() > 0:
        data_xml = read_text(data_path)
    var rules_xml = String("")
    if rules_path.byte_length() > 0:
        rules_xml = read_text(rules_path)
    var caps = allow_caps(allow)
    var ctx = NativeCtx(root)
    var result = run_case(program_xml, data_xml, rules_xml, caps, trace, ctx.copy())
    print(result[0])
    if result[1]:
        raise Error("mxrun: workflow failed")
