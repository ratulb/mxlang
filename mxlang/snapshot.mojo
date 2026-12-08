# `mxlang::Snapshot`: encode/decode one `Machine` boundary state.
#
# Snapshot identity is the program, not the process: the encoded document
# carries a unit content hash over the installed code view, the entry, and the
# three frozen fingerprints. Restore re-installs code from a `Program` and
# fails closed on any mismatch; it never trusts op ids from the document
# (`op == bind(unit, node)` is re-checked for every activation).
#
# Code-derived `TagCtx` fields (unit, eval ops, symbols, natives, caps, effect
# names) are not stored; `Machine` re-installs them. Runtime state (data,
# scopes, blobs, output, activation stack, unwind stack, pending effect,
# faults, counters) is stored and restored.

from mxtree import XMLform

from .activation import Activation
from .activation_loop import Machine
from .bind import bind
from .common import (
    KIND_BOOL,
    KIND_FLOAT,
    KIND_INT,
    KIND_TEXT,
    fnv1a,
    x_child,
    x_count,
    x_tag,
)
from .directive import Directive
from .effect import Effect
from .effect_result import EffectPart, EffectResult
from .fault import Fault
from .limits import MachineLimits
from .numbers import Value, parse_int, parse_number
from .program import Program
from .registry import FrozenRegistry
from .scope import ScopeTable
from .unit import Symbol, Unit
from .unwind import UnwindState


comptime SNAPSHOT_VERSION = 2


# ---- small node helpers -----------------------------------------------------

def _attr_int(node: XMLform, name: String, default: Int = 0) raises -> Int:
    return parse_int(node.getAttribute(name, String(default)))


def _attr_bool(node: XMLform, name: String, default: Bool = False) raises -> Bool:
    return node.getAttribute(name, "1" if default else "0") == "1"


def _put_int(mut node: XMLform, name: String, value: Int) raises:
    _ = node.setAttribute(name, String(value))


def _put_bool(mut node: XMLform, name: String, value: Bool) raises:
    _ = node.setAttribute(name, "1" if value else "0")


def _maybe_child(node: XMLform, tag: String) raises -> Optional[XMLform]:
    for i in range(x_count(node)):
        var child = x_child(node, i)
        if x_tag(child) == tag:
            return Optional[XMLform](child)
    return Optional[XMLform]()


def _required_child(node: XMLform, tag: String) raises -> XMLform:
    var found = _maybe_child(node, tag)
    if not found:
        raise Error("state: snapshot missing <" + tag + ">")
    return found.value()


# ---- value / tree codecs ----------------------------------------------------

def _encode_value(mut parent: XMLform, name: String, value: Value) raises:
    var node = parent.addElement(name)
    _put_int(node, "kind", value.kind)
    _ = node.setText(value.canonical())


def _decode_value(node: XMLform) raises -> Value:
    var kind = _attr_int(node, "kind", KIND_TEXT)
    var text = node.text()
    if kind == KIND_INT:
        return Value.from_int(parse_int(text))
    if kind == KIND_FLOAT:
        return Value.from_float(parse_number(text).float_value)
    if kind == KIND_BOOL:
        return Value.from_bool(text == "true")
    return Value.from_text(text)


def _encode_tree(mut parent: XMLform, name: String, tree: XMLform) raises:
    var wrapper = parent.addElement(name)
    _ = wrapper.appendChild(tree.clone())


def _decode_tree(wrapper: XMLform) raises -> XMLform:
    if x_count(wrapper) == 0:
        raise Error("state: snapshot <" + x_tag(wrapper) + "> missing tree")
    return x_child(wrapper, 0).clone()


def _encode_opt_tree(
    mut parent: XMLform, name: String, tree: Optional[XMLform]
) raises:
    if tree:
        _encode_tree(parent, name, tree.value())


def _decode_opt_tree(parent: XMLform, name: String) raises -> Optional[XMLform]:
    var found = _maybe_child(parent, name)
    if not found:
        return Optional[XMLform]()
    return Optional[XMLform](_decode_tree(found.value()))


# ---- fault / effect codecs --------------------------------------------------

def _encode_fault(mut parent: XMLform, name: String, fault: Fault) raises:
    var node = parent.addElement(name)
    _ = node.setAttribute("code", fault.code)
    _ = node.setAttribute("subcode", fault.subcode)
    _ = node.setAttribute("message", fault.message)
    _ = node.setAttribute("detail", fault.detail)
    _put_int(node, "line", fault.line)
    _put_int(node, "col", fault.col)
    _ = node.setAttribute("tag", fault.tag)
    _put_int(node, "step", fault.step)
    if fault.node:
        _encode_tree(node, "node", fault.node.value())


def _decode_fault(node: XMLform) raises -> Fault:
    var fault = Fault()
    fault.code = node.getAttribute("code", "")
    fault.subcode = node.getAttribute("subcode", "")
    fault.message = node.getAttribute("message", "")
    fault.detail = node.getAttribute("detail", "")
    fault.line = _attr_int(node, "line", -1)
    fault.col = _attr_int(node, "col", -1)
    fault.tag = node.getAttribute("tag", "")
    fault.step = _attr_int(node, "step", -1)
    fault.node = _decode_opt_tree(node, "node")
    return fault^


def _encode_effect(mut parent: XMLform, name: String, effect: Effect) raises:
    var node = parent.addElement(name)
    _put_int(node, "kind", effect.kind)
    _put_int(node, "seq", effect.seq)
    _encode_tree(node, "payload", effect.payload)


def _decode_effect(node: XMLform) raises -> Effect:
    return Effect(
        _attr_int(node, "kind"),
        _decode_tree(_required_child(node, "payload")),
        _attr_int(node, "seq"),
    )


def _encode_opt_effect(
    mut parent: XMLform, name: String, effect: Optional[Effect]
) raises:
    if effect:
        _encode_effect(parent, name, effect.value())


def _decode_opt_effect(parent: XMLform, name: String) raises -> Optional[Effect]:
    var found = _maybe_child(parent, name)
    if not found:
        return Optional[Effect]()
    return Optional[Effect](_decode_effect(found.value()))


def _encode_effect_result(
    mut parent: XMLform, name: String, result: EffectResult
) raises:
    var node = parent.addElement(name)
    _put_int(node, "kind", result.kind)
    _encode_value(node, "value", result.value)
    _encode_opt_tree(node, "tree", result.tree)
    var parts = node.addElement("parts")
    for part in result.parts:
        var entry = parts.addElement("part")
        _ = entry.setAttribute("name", part.name)
        _put_int(entry, "kind", part.kind)
        _encode_value(entry, "value", part.value)
        _encode_opt_tree(entry, "tree", part.tree)


def _decode_effect_result(node: XMLform) raises -> EffectResult:
    var result = EffectResult()
    result.kind = _attr_int(node, "kind")
    result.value = _decode_value(_required_child(node, "value"))
    result.tree = _decode_opt_tree(node, "tree")
    var parts = _required_child(node, "parts")
    for i in range(x_count(parts)):
        var entry = x_child(parts, i)
        var part = EffectPart()
        part.name = entry.getAttribute("name", "")
        part.kind = _attr_int(entry, "kind")
        part.value = _decode_value(_required_child(entry, "value"))
        part.tree = _decode_opt_tree(entry, "tree")
        result.parts.append(part^)
    return result^


# ---- scope codec ------------------------------------------------------------

def _encode_scopes(mut parent: XMLform, scopes: ScopeTable) raises:
    var node = parent.addElement("scopes")
    for i in range(len(scopes.parents)):
        var scope = node.addElement("scope")
        _put_int(scope, "parent", scopes.parents[i])
        _put_bool(scope, "live", scopes.live[i])
    for i in range(len(scopes.names)):
        var entry = node.addElement("binding")
        _put_int(entry, "scope", scopes.owners[i])
        _ = entry.setAttribute("name", scopes.names[i])
        _encode_value(entry, "value", scopes.values[i])
    for i in range(len(scopes.free)):
        var freed = node.addElement("free")
        _put_int(freed, "id", scopes.free[i])


def _decode_scopes(node: XMLform) raises -> ScopeTable:
    var scopes = ScopeTable()
    scopes.parents = List[Int]()
    scopes.live = List[Bool]()
    scopes.owners = List[Int]()
    scopes.names = List[String]()
    scopes.values = List[Value]()
    scopes.free = List[Int]()
    for i in range(x_count(node)):
        var entry = x_child(node, i)
        var tag = x_tag(entry)
        if tag == "scope":
            scopes.parents.append(_attr_int(entry, "parent", -1))
            scopes.live.append(_attr_bool(entry, "live"))
        elif tag == "binding":
            scopes.owners.append(_attr_int(entry, "scope", -1))
            scopes.names.append(entry.getAttribute("name", ""))
            scopes.values.append(_decode_value(_required_child(entry, "value")))
        elif tag == "free":
            scopes.free.append(_attr_int(entry, "id"))
        else:
            raise Error("state: snapshot unknown scope entry <" + tag + ">")
    if len(scopes.live) != len(scopes.parents):
        raise Error("state: snapshot scope table length mismatch")
    if (
        len(scopes.owners) != len(scopes.names)
        or len(scopes.names) != len(scopes.values)
    ):
        raise Error("state: snapshot scope binding length mismatch")
    for i in range(len(scopes.parents)):
        var parent = scopes.parents[i]
        if parent < -1 or parent >= len(scopes.parents):
            raise Error("state: snapshot scope parent out of range")
    scopes.heads = List[Int]()
    for _ in range(len(scopes.parents)):
        scopes.heads.append(-1)
    scopes.prev = List[Int]()
    for i in range(len(scopes.names)):
        scopes.prev.append(-1)
        var owner = scopes.owners[i]
        if owner >= 0 and owner < len(scopes.heads):
            scopes.prev[i] = scopes.heads[owner]
            scopes.heads[owner] = i
    return scopes^


# ---- machine codec ----------------------------------------------------------

def _units_hash(
    units: List[Unit],
    symbols: List[Symbol],
    frozen: FrozenRegistry,
    entry_unit: Int,
    entry_node: Int,
) -> String:
    # Same ingredients as Program's content hash, compressed to one token
    # because XML attributes cannot carry the \x1e/\x1f separators.
    var text = String("")
    for i in range(len(units)):
        text += units[i].content_hash + "\x1e"
    text += (
        frozen.op_fingerprint
        + "\x1f"
        + frozen.native_fingerprint
        + "\x1f"
        + frozen.effect_fingerprint
        + "\x1f"
        + String(entry_unit)
        + "\x1f"
        + String(entry_node)
    )
    for i in range(len(symbols)):
        text += (
            "\x1e"
            + symbols[i].name
            + "\x1f"
            + symbols[i].kind
            + "\x1f"
            + String(symbols[i].unit)
            + "\x1f"
            + String(symbols[i].node)
        )
    return fnv1a(text)


def encode_machine_snapshot(machine: Machine) raises -> XMLform:
    """Encode one machine boundary state as a self-describing XML document."""
    var root = XMLform("snapshot")
    _put_int(root, "version", SNAPSHOT_VERSION)

    var identity = root.addElement("program")
    _ = identity.setAttribute(
        "units_hash",
        _units_hash(
            machine.code.ptr[].units,
            machine.code.ptr[].symbols,
            machine.code.ptr[].frozen,
            machine.code.ptr[].entry_unit,
            machine.code.ptr[].entry_node,
        ),
    )
    _put_int(identity, "generation", machine.generation)
    _put_int(identity, "entry_unit", machine.code.ptr[].entry_unit)
    _put_int(identity, "entry_node", machine.code.ptr[].entry_node)
    _ = identity.setAttribute(
        "op_fingerprint", machine.code.ptr[].frozen.op_fingerprint
    )
    _ = identity.setAttribute(
        "native_fingerprint", machine.code.ptr[].frozen.native_fingerprint
    )
    _ = identity.setAttribute(
        "effect_fingerprint", machine.code.ptr[].frozen.effect_fingerprint
    )

    var state = root.addElement("machine")
    _put_int(state, "status", machine.status)
    _put_int(state, "steps", machine.steps)
    _put_int(state, "fuel", machine.limits.fuel)
    _put_int(state, "max_call_depth", machine.limits.max_call_depth)
    _put_int(state, "max_output_bytes", machine.limits.max_output_bytes)
    _put_bool(state, "started", machine.started)
    _put_int(state, "directive", machine.pending.code)
    _put_int(state, "directive_arg", machine.pending.arg)
    _put_int(state, "directive_unit", machine.directive_unit)
    _encode_fault(state, "fault", machine.fault)
    _encode_opt_effect(state, "pending_effect", machine.pending_effect)

    var ctx_node = root.addElement("ctx")
    _put_int(ctx_node, "scope", machine.ctx.scope)
    _put_int(ctx_node, "steps", machine.ctx.steps)
    _put_int(ctx_node, "fuel", machine.ctx.fuel)
    _put_int(ctx_node, "effect_seq", machine.ctx.effect_seq)
    _put_int(ctx_node, "call_unit", machine.ctx.call_unit)
    _ = ctx_node.setAttribute("fault_code", machine.ctx.fault_code)
    _ = ctx_node.setAttribute("fault_subcode", machine.ctx.fault_subcode)
    _put_bool(ctx_node, "has_return", machine.ctx.has_return)
    _put_bool(ctx_node, "has_return_tree", machine.ctx.has_return_tree)
    _put_bool(ctx_node, "has_call_tree", machine.ctx.has_call_tree)
    _put_bool(ctx_node, "has_call_value", machine.ctx.has_call_value)
    _encode_value(ctx_node, "return_value", machine.ctx.return_value)
    _encode_opt_tree(ctx_node, "return_tree", machine.ctx.return_tree)
    _encode_value(ctx_node, "call_value", machine.ctx.call_value)
    _encode_opt_tree(ctx_node, "call_tree", machine.ctx.call_tree)
    if machine.ctx.effect_result:
        _encode_effect_result(
            ctx_node, "effect_result", machine.ctx.effect_result.value()
        )
    _encode_opt_effect(ctx_node, "pending_effect", machine.ctx.pending_effect)
    _encode_tree(ctx_node, "data", machine.ctx.data)
    _encode_tree(ctx_node, "input", machine.ctx.input)
    _encode_tree(ctx_node, "message", machine.ctx.message)
    _encode_tree(ctx_node, "result", machine.ctx.out_doc)
    _encode_scopes(ctx_node, machine.ctx.scopes)
    var blobs = ctx_node.addElement("blobs")
    for i in range(len(machine.ctx.blobs)):
        _encode_tree(blobs, "item", machine.ctx.blobs[i])
    var output = ctx_node.addElement("output")
    for i in range(len(machine.ctx.output)):
        _ = output.addElement("line").setText(machine.ctx.output[i])

    var stack = root.addElement("stack")
    for i in range(len(machine.stack)):
        var entry = stack.addElement("activation")
        _put_int(entry, "op", machine.stack[i].op)
        _put_int(entry, "node", machine.stack[i].node)
        _put_int(entry, "unit", machine.stack[i].unit)
        _put_int(entry, "cursor", machine.stack[i].cursor)
        _put_int(entry, "s0", machine.stack[i].s0)
        _put_int(entry, "s1", machine.stack[i].s1)
        _put_int(entry, "s2", machine.stack[i].s2)
        _put_int(entry, "scope", machine.stack[i].scope)

    var unwinds = root.addElement("unwinds")
    for i in range(machine.unwinds.len()):
        var entry = unwinds.addElement("state")
        _put_int(entry, "kind", machine.unwinds.states[i].kind)
        _encode_fault(entry, "fault", machine.unwinds.states[i].fault)
        _encode_value(entry, "value", machine.unwinds.states[i].value)
    return root^


def _check_program_identity(identity: XMLform, program: Program) raises:
    if _attr_int(identity, "entry_unit", -1) != program.entry_unit or _attr_int(
        identity, "entry_node", -1
    ) != program.entry_node:
        raise Error("state: snapshot entry mismatch")
    if identity.getAttribute("op_fingerprint", "") != program.frozen.op_fingerprint:
        raise Error("state: snapshot op fingerprint mismatch")
    if (
        identity.getAttribute("native_fingerprint", "")
        != program.frozen.native_fingerprint
    ):
        raise Error("state: snapshot native fingerprint mismatch")
    if (
        identity.getAttribute("effect_fingerprint", "")
        != program.frozen.effect_fingerprint
    ):
        raise Error("state: snapshot effect fingerprint mismatch")
    var symbols = List[Symbol]()
    for i in range(len(program.symbols)):
        symbols.append(program.symbols[i].symbol())
    if identity.getAttribute("units_hash", "") != _units_hash(
        program.units,
        symbols,
        program.frozen,
        program.entry_unit,
        program.entry_node,
    ):
        raise Error("state: snapshot program content hash mismatch")


def decode_machine_snapshot(
    var program: Program, snapshot: XMLform, max_steps: Int = -1
) raises -> Machine:
    """Restore a machine from a snapshot, re-binding code from `program`.

    Fails closed on version, entry, fingerprint, content-hash, activation-op,
    and table-shape mismatches. `max_steps >= 0` overrides the stored budget.
    """
    if x_tag(snapshot) != "snapshot":
        raise Error("state: snapshot root must be <snapshot>")
    if _attr_int(snapshot, "version", 0) != SNAPSHOT_VERSION:
        raise Error("state: unsupported snapshot version")
    var identity = _required_child(snapshot, "program")
    _check_program_identity(identity, program)
    var state = _required_child(snapshot, "machine")
    var ctx_node = _required_child(snapshot, "ctx")
    var data = _decode_tree(_required_child(ctx_node, "data"))
    var limits = MachineLimits(
        fuel=_attr_int(state, "fuel", 100000),
        max_call_depth=_attr_int(state, "max_call_depth", 1000),
        max_output_bytes=_attr_int(state, "max_output_bytes", 1048576),
    )
    if max_steps >= 0:
        limits.fuel = max_steps
    var machine = Machine(program^, data, limits)

    machine.status = _attr_int(state, "status")
    machine.steps = _attr_int(state, "steps")
    machine.limits = limits
    machine.started = _attr_bool(state, "started")
    machine.pending = Directive(
        _attr_int(state, "directive"), _attr_int(state, "directive_arg")
    )
    machine.directive_unit = _attr_int(state, "directive_unit")
    machine.fault = _decode_fault(_required_child(state, "fault"))
    machine.pending_effect = _decode_opt_effect(state, "pending_effect")

    machine.ctx.scope = _attr_int(ctx_node, "scope")
    machine.ctx.steps = _attr_int(ctx_node, "steps")
    machine.ctx.fuel = _attr_int(ctx_node, "fuel")
    machine.ctx.effect_seq = _attr_int(ctx_node, "effect_seq")
    machine.ctx.call_unit = _attr_int(ctx_node, "call_unit", -1)
    machine.ctx.fault_code = ctx_node.getAttribute("fault_code", "")
    machine.ctx.fault_subcode = ctx_node.getAttribute("fault_subcode", "")
    machine.ctx.has_return = _attr_bool(ctx_node, "has_return")
    machine.ctx.has_return_tree = _attr_bool(ctx_node, "has_return_tree")
    machine.ctx.has_call_tree = _attr_bool(ctx_node, "has_call_tree")
    machine.ctx.has_call_value = _attr_bool(ctx_node, "has_call_value")
    machine.ctx.return_value = _decode_value(
        _required_child(ctx_node, "return_value")
    )
    machine.ctx.return_tree = _decode_opt_tree(ctx_node, "return_tree")
    machine.ctx.call_value = _decode_value(_required_child(ctx_node, "call_value"))
    machine.ctx.call_tree = _decode_opt_tree(ctx_node, "call_tree")
    var result_node = _maybe_child(ctx_node, "effect_result")
    if result_node:
        machine.ctx.effect_result = Optional[EffectResult](
            _decode_effect_result(result_node.value())
        )
    machine.ctx.pending_effect = _decode_opt_effect(ctx_node, "pending_effect")
    machine.ctx.input = _decode_tree(_required_child(ctx_node, "input"))
    machine.ctx.message = _decode_tree(_required_child(ctx_node, "message"))
    machine.ctx.out_doc = _decode_tree(_required_child(ctx_node, "result"))
    machine.ctx.scopes = _decode_scopes(_required_child(ctx_node, "scopes"))
    machine.ctx.blobs = List[XMLform]()
    var blobs = _required_child(ctx_node, "blobs")
    for i in range(x_count(blobs)):
        machine.ctx.blobs.append(_decode_tree(x_child(blobs, i)))
    machine.ctx.output = List[String]()
    machine.ctx.output_bytes = 0
    var output = _required_child(ctx_node, "output")
    for i in range(x_count(output)):
        var line = x_child(output, i).text()
        machine.ctx.output.append(line)
        machine.ctx.output_bytes += line.byte_length()

    var stack_node = _required_child(snapshot, "stack")
    for i in range(x_count(stack_node)):
        var entry = x_child(stack_node, i)
        var unit = _attr_int(entry, "unit")
        var node = _attr_int(entry, "node")
        var op = _attr_int(entry, "op")
        if unit < 0 or unit >= len(machine.code.ptr[].units):
            raise Error("state: snapshot activation unit out of range")
        if bind(machine.code.ptr[].units[unit].copy(), node) != op:
            raise Error("state: snapshot activation op mismatch")
        var activation = Activation(op, node, scope=_attr_int(entry, "scope"), unit=unit)
        activation.cursor = _attr_int(entry, "cursor")
        activation.s0 = _attr_int(entry, "s0")
        activation.s1 = _attr_int(entry, "s1")
        activation.s2 = _attr_int(entry, "s2")
        machine.stack.append(activation^)

    var unwinds_node = _required_child(snapshot, "unwinds")
    for i in range(x_count(unwinds_node)):
        var entry = x_child(unwinds_node, i)
        machine.unwinds.push(
            UnwindState(
                _attr_int(entry, "kind"),
                _decode_fault(_required_child(entry, "fault")),
                _decode_value(_required_child(entry, "value")),
            )
        )
    return machine^
