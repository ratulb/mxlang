"""Run one workflow program through the target kernel.

Usage:
    mxrun program.xml [--data d.xml] [--rules r.xml] [--trace]
                      [--allow pure,read,write,exec,net,all] [--root DIR]

Prints one <RESPONSE> XML envelope on stdout. Trace lines go to stderr.
Effects are resolved in-process through the built-in invokable table; there is
no actor, service, or database host here.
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
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
    Echo,
    EffectResult,
    FsExists,
    FsRead,
    FsWrite,
    InvokableTable,
    JsonParse,
    JsonStringify,
    Machine,
    NativeCtx,
    Program,
    Value,
    XmlParse,
    XmlSerialize,
    caps_allows,
    data_limits,
    embedding_authoring_registry,
    invokable_table,
    native_fault_code,
    parse_data_xml,
    parse_int,
    replace_root_contents,
    x_attr,
    x_tag,
    x_text,
)


def usage() -> String:
    return String(
        "usage: mxrun program.xml [--data d.xml] [--rules r.xml] [--trace] "
        + "[--allow pure,read,write,exec,net,all] [--root DIR]"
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
        JsonParse,
        JsonStringify,
        FsRead,
        FsWrite,
        FsExists,
        Echo,
    ]()


def failure_envelope(code: String, message: String) raises -> String:
    var response = XMLform("RESPONSE")
    _ = response.setAttribute("status", "FAILURE")
    _ = response.setAttribute("corr", "")
    var error = response.addElement("error")
    _ = error.setAttribute("code", code)
    _ = error.setAttribute("message", message)
    return response.toString(pretty=True)


def success_envelope(machine: Machine) raises -> String:
    var response = XMLform("RESPONSE")
    _ = response.setAttribute("status", "SUCCESS")
    _ = response.setAttribute("corr", "")
    var meta = response.addElement("meta")
    _ = meta.setAttribute("steps", String(machine.steps))
    var payload = response.addElement("payload")
    var result = payload.addElement("result")
    if machine.has_result_tree():
        replace_root_contents(result, machine.result_tree())
    elif machine.has_result():
        _ = result.setText(machine.result().canonical())
    if machine.output_text().byte_length() > 0:
        var output = payload.addElement("output")
        _ = output.setText(machine.output_text())
    return response.toString(pretty=True)


def fault_envelope(machine: Machine) raises -> String:
    var response = XMLform("RESPONSE")
    _ = response.setAttribute("status", "FAILURE")
    _ = response.setAttribute("corr", "")
    var error = response.addElement("error")
    _ = error.setAttribute("code", machine.fault.code)
    _ = error.setAttribute("message", machine.fault.message)
    _ = error.setAttribute("subcode", machine.fault.subcode)
    return response.toString(pretty=True)


def trace_current(machine: Machine) raises:
    var top = String("<none>")
    if len(machine.stack) > 0:
        var act = machine.stack[len(machine.stack) - 1].copy()
        top = String(act.unit) + ":" + String(act.node)
    print(
        String("step ")
        + String(machine.steps)
        + "  "
        + String(machine.status)
        + "  "
        + top,
        file=stderr,
    )


def resolve_effect(
    mut machine: Machine,
    table: InvokableTable,
    caps: Int,
    native_ctx: NativeCtx,
) raises:
    var effect = machine.pending_effect.value().copy()
    var request = effect.payload
    var tag = x_tag(request)
    if tag != "invoke":
        machine.resume_fault("state", "unsupported effect request <" + tag + ">")
        return
    var tool = parse_int(x_attr(request, "id", "-1"))
    var name = x_attr(request, "name", "")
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
                machine.resume_fault("type", "invoke input is not a single XML document")
                return
    if not found_input:
        machine.resume_fault("type", "invoke input is missing")
        return
    var output = XMLform("out")
    try:
        table.invoke(tool, input, output, native_ctx.copy())
    except e:
        var message = String(e)
        machine.resume_fault(native_fault_code(message), message)
        return
    if len(output) > 0 or len(output.attributeNames()) > 0:
        machine.resume_effect(EffectResult.from_tree(output))
    else:
        machine.resume_effect(EffectResult.from_value(Value.from_text(x_text(output))))


def run_case(
    program_xml: String,
    data_xml: String,
    rules_xml: String,
    caps: Int,
    trace: Bool,
    native_ctx: NativeCtx,
) raises -> Tuple[String, Bool]:
    try:
        var data = parse_data_xml(data_xml)
        var sources = List[XMLform]()
        sources.append(XMLform.parse(program_xml.copy()))
        if rules_xml.byte_length() > 0:
            sources.append(XMLform.parse(rules_xml.copy()))
        var table = native_table()
        var registry = embedding_authoring_registry()
        registry.invokable = table.copy()
        registry.allowed_caps = caps
        var frozen = registry.freeze()
        var program = Program(sources^, frozen)
        var machine = Machine(program^, data)
        while machine.status == STATUS_RUNNING or machine.status == STATUS_EFFECT:
            if trace:
                trace_current(machine)
            if machine.status == STATUS_EFFECT:
                resolve_effect(machine, table, caps, native_ctx.copy())
            else:
                machine.run()
        if machine.status == STATUS_DONE:
            return success_envelope(machine), False
        if machine.status == STATUS_FAULTED:
            return fault_envelope(machine), True
        var code = String("state")
        var message = String("workflow stopped without completing")
        if machine.status == STATUS_SUSPENDED:
            code = String("budget")
            message = String("fuel exhausted")
        return failure_envelope(code, message), True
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
    var native_ctx = NativeCtx(root)
    var result = run_case(program_xml, data_xml, rules_xml, caps, trace, native_ctx)
    print(result[0])
    if result[1]:
        raise Error("mxrun: workflow failed")
