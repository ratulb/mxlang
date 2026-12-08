"""Reusable pure runner: parse inputs, drive one Machine, format the envelope.

A host supplies an `EffectHandler` for the effects it owns. `mxlang` never
imports a service, database, actor, or assembly host.
"""
from std.sys import stderr

from mxtree import XMLform, data_limits

from .common import (
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
    parse_data_xml,
    x_attr,
    x_tag,
    x_text,
)
from .effect_result import EffectResult
from .fault import native_fault_code
from .capability import CapabilitySet, capabilities_allow
from .invokables import InvokableTable, NativeSpec, native_spec
from .activation_loop import Machine
from .native_ctx import NativeCtx
from .natives import (
    Echo,
    FsExists,
    FsRead,
    FsWrite,
    JsonParse,
    JsonStringify,
    XmlParse,
    XmlSerialize,
)
from .numbers import Value, parse_int
from .paths import replace_root_contents
from .program import Program
from .standard import embedding_authoring_registry


trait EffectHandler:
    """Host-owned resolution of parked effects."""

    def table(self) -> InvokableTable:
        ...

    def handle(mut self, mut machine: Machine) raises:
        ...


struct InvokeHandler(EffectHandler, Copyable, Movable):
    """Baseline handler: resolve `<invoke>` against a native table."""

    var invokables: InvokableTable
    var caps: CapabilitySet
    var ctx: NativeCtx

    def __init__(
        out self, invokables: InvokableTable, caps: CapabilitySet, ctx: NativeCtx
    ):
        self.invokables = invokables.copy()
        self.caps = caps.copy()
        self.ctx = ctx.copy()

    def table(self) -> InvokableTable:
        return self.invokables.copy()

    def handle(mut self, mut machine: Machine) raises:
        var effect = machine.pending_effect.value().copy()
        var request = effect.payload
        var tag = x_tag(request)
        if tag != "invoke":
            machine.resume_fault("state", "unsupported effect request <" + tag + ">")
            return
        var tool = parse_int(x_attr(request, "id", "-1"))
        if not capabilities_allow(self.invokables.caps(tool), self.caps):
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
            self.invokables.invoke(tool, input, output, self.ctx.copy())
        except e:
            var message = String(e)
            machine.resume_fault(native_fault_code(message), message)
            return
        if len(output) > 0 or len(output.attributeNames()) > 0:
            machine.resume_effect(EffectResult.from_tree(output))
        else:
            machine.resume_effect(
                EffectResult.from_value(Value.from_text(x_text(output)))
            )


def baseline_native_table() raises -> InvokableTable:
    var entries = List[NativeSpec]()
    entries.append(native_spec[XmlParse]())
    entries.append(native_spec[XmlSerialize]())
    entries.append(native_spec[JsonParse]())
    entries.append(native_spec[JsonStringify]())
    entries.append(native_spec[FsRead]())
    entries.append(native_spec[FsWrite]())
    entries.append(native_spec[FsExists]())
    entries.append(native_spec[Echo]())
    return InvokableTable(entries^)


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


def run_case[H: EffectHandler](
    program_xml: String,
    data_xml: String,
    rules_xml: String,
    caps: CapabilitySet,
    trace: Bool,
    mut handler: H,
) raises -> Tuple[String, Bool]:
    try:
        var data = parse_data_xml(data_xml)
        var sources = List[XMLform]()
        sources.append(XMLform.parse(program_xml.copy()))
        if rules_xml.byte_length() > 0:
            sources.append(XMLform.parse(rules_xml.copy()))
        var registry = embedding_authoring_registry()
        registry.invokable = handler.table()
        registry.allowed_caps = caps.copy()
        var frozen = registry.freeze()
        var program = Program(sources^, frozen)
        var machine = Machine(program^, data)
        while machine.status == STATUS_RUNNING or machine.status == STATUS_EFFECT:
            if trace:
                trace_current(machine)
            if machine.status == STATUS_EFFECT:
                handler.handle(machine)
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
