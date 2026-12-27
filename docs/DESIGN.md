# mxlang design

`mxlang` is a tag-driven XML workflow interpreter. This document describes
its kernel, tag contract, program loading, machine loop, effects, faults,
capabilities, natives, snapshots, extensions, and workflow/xrule syntax.

**Why this shape.** A program that can only leave through an explicit effect
can be paused at any effect, saved as data, restored elsewhere, and replayed
from recorded effect results. Everything below - the five-thing kernel, tags
that own their behavior, frozen tables, content-hashed snapshots - exists to
keep that property true.

## Contents

1. [Scope](#1-scope)
2. [Ownership: tags own behavior, the kernel coordinates](#2-ownership-tags-own-behavior-the-kernel-coordinates)
3. [The kernel](#3-the-kernel)
4. [The tag contract](#4-the-tag-contract)
5. [Program structure](#5-program-structure)
6. [Activation and the unwind stack](#6-activation-and-the-unwind-stack)
7. [Loading a program](#7-loading-a-program)
8. [The machine loop](#8-the-machine-loop)
9. [Effects, faults, capabilities](#9-effects-faults-capabilities)
10. [Natives](#10-natives)
11. [Snapshots](#11-snapshots)
12. [Providers and extensions](#12-providers-and-extensions)
13. [Workflow and xrule syntax](#13-workflow-and-xrule-syntax)
14. [Glossary](#14-glossary)

**How to read this document.** Sections 1-4: concepts. Sections 5-8: loading
and execution. Sections 9-12: host contracts (effects, faults, natives,
snapshots, extensions). Section 13: workflow/xrule syntax, readable on its
own. Section 14: glossary. Terms are defined where they first appear.

## 1. Scope

`mxlang` is a small, standalone, pure, tag-driven program runtime:

- input: a `Program` plus a data document;
- output: a result (value or tree delivered into `$out`), accumulated output
  text, a parked `Effect` for the host to resolve, or a `Fault`;
- dependencies: `mxtree` only;
- no hidden I/O and no global state.

It is not a service, an actor system, a database client, or a persistence
layer. Providers and hosts supply those around it: `mxloom` assembles actors
and services, `mxdb-pg` executes database effects, `mx-http` moves bytes, and
`mxpersist` defines the storage contracts. In the kernel there are no actor,
database, or persistence symbols - only interpretation; the extension tag sets
under `mxlang/extensions/` name them, and the kernel-seam guard
(`check-kernel-seam`) keeps them out of the kernel.

Three layers share the work:

| Layer | Owns |
|---|---|
| kernel | the loop, activations, scope, effect parking, fuel and faults |
| tags | everything language-specific: statements, expressions, control flow, workflow and xrule structure |
| providers | additional tag sets and effect kinds registered before the tables are frozen |

Non-goals: no I/O in the kernel, no concurrency inside the kernel, no runtime
plugin discovery, and no per-tag branches in the kernel.

### What a host can rely on

| Guarantee | Where it comes from | Test |
|---|---|---|
| No I/O or hidden global state in the interpreter | kernel invariants (Section 3) | `check-no-forbidden-imports`, `check-kernel-seam` |
| A parked machine round-trips through a snapshot to the same observable state | Section 11 | `tests/test_snapshot.mojo` |
| Restore fails closed on any version, entry, fingerprint, content-hash or activation-op mismatch | Section 11 | `tests/test_snapshot.mojo` (fail-closed cases) |
| Capability bits depend only on the declared names, not declaration order | Section 5; CAPABILITIES.md | `tests/test_capability.mojo` |
| The workflow language behaves as documented in Section 13 | Section 13 | `pixi run test-tasks` |

## 2. Ownership: tags own behavior, the kernel coordinates

The component that owns a piece of behavior also owns the decisions about
that behavior. The kernel coordinates execution; it does not know how an
`IF` validates its children, how a `CALL` checks its arguments, or how a
`RETURN` behaves. It dispatches to the tag's implementation and acts on the
`Directive` it gets back (Section 4). If a lifecycle operation does not apply
to a tag, the tag does nothing for that operation - the kernel never invents
central logic to compensate.

- the kernel and the registry hold no tag-specific branches
  (`if tag == "IF"`, hardcoded `<workflow>`, per-tag rule tables);
- dispatch is a dense table index (`binding[node_id]`), never a per-step
  string lookup or a boxed trait-object vtable - this holds for expressions
  too, whose `eval` is reached through the same binding;
- the kernel matches on the `Directive` code, not on tag names;
- ownership does not remove contracts: `OpSpec`, `Directive`, `Activation`,
  `Effect`, `Fault`, `Unit`, `Program`, the frozen tables, fingerprints,
  scope and limits all still exist.

## 3. The kernel

The kernel owns exactly five things:

1. the execution loop;
2. the activation stack (`Activation`);
3. the scope/value table;
4. effect parking and resumption (`Effect`);
5. fuel and faults (`Fault`).

Everything else is a tag or a provider. `IF`, `SET`, `GET`, `CALL`, `TRY`,
`RETURN`, `BREAK`, `CONTINUE`, `FINALLY`, `workflow`, `xrule` and the XML view
pipeline are tags; database, actor and LLM tags are extension providers.

Kernel invariants:

1. `op == bind(unit, node)` for every activation.
2. Activation state `s0..s2` holds integers only; `Value` and `Fault` live in
   the scope table, the `TagCtx`, or the unwind stack.
3. Activations are fixed size - no strings, no provider payloads, no
   serialization tax per step.
4. No hidden I/O and no hidden global state.
5. Identity is content-based: all three fingerprints (op, native, effect) are
   verified when a `Machine` installs a `Program` and again on snapshot
   restore, and snapshot activations are rebound and rechecked (Section 11).
   Providers register first; the registry is then frozen once - there is no
   runtime plugin discovery.

## 4. The tag contract

A tag implements up to six lifecycle operations. Most tags need one or two.

| Operation | When it runs | Returns |
|---|---|---|
| `validate` | load time, per construct | nothing (self-check) |
| `eval` | expression position, hot path | `Value` |
| `exec` | statement position, inline | `Directive` |
| `enter` | an activation starts | `Directive` |
| `resume` | a child or effect finished | `Directive` |
| `unwind` | `RETURN`/`BREAK`/`CONTINUE`/fault passes through | `Directive` |

`validate` is a load-time check owned by the tag. `eval` returns a value, not
a directive, and must not mutate the document or the stack.
`exec` runs a statement. `enter`, `resume` and `unwind` are the activation
lifecycle. There is no `exit`: `unwind` is the single non-local exit. There
is no `before`/`after` hook and no cross-tag ordering.

A tag that does not implement an operation behaves as the correct noop for
that phase: success for `validate`, `DONE` for `exec`, `enter` and `resume`,
and `PASS` for `unwind`. The default noop `eval` returns an empty `Value`
and is not called outside expression position.

### A small trace

Take `<IF>` in statement position. Its `exec` evaluates the condition child
with `eval` (expressions run inline; no activation is opened for them), then
answers `PUSH` with the `THEN` or `ELSE` block. The kernel pushes an `IF`
activation, runs the block, and when the block answers `DONE`, calls `IF`'s
`resume`, which answers `DONE` and pops. If the block instead raises
`RETURN`, the kernel unwinds: `IF`'s `unwind` answers `PASS` (the default)
and unwinding continues outward.

### `Directive`

```text
Directive { code, arg }
DONE | PUSH(child) | STAY | YIELD(effect) | HALT | RAISE(kind) | PASS
```

- `DONE` - this activation or statement finished.
- `PUSH(child)` - run the child, then resume me.
- `STAY` - keep the activation and step it again.
- `YIELD(effect)` - park the machine; resume the issuing tag with the result.
  The `Directive` itself carries only `code` and `arg`; the effect payload
  travels through `TagCtx` (the tag emits it, the kernel takes it when
  parking).
- `HALT` - stop the program.
- `RAISE(kind)` - begin unwinding with `kind` and `arg` (`arg` holds the
  unwind kind).
- `PASS` - `unwind` did not handle this; keep unwinding.

Tags never mutate the activation stack themselves; they return a directive
and the kernel applies it.

### The leaf rule

`PUSH(leaf)` runs the leaf inline: no activation is pushed for a leaf that
completes inline. A transient activation exists only when a leaf yields an
effect, because `resume` needs an owner.

### Unwinding and `FINALLY`

`RETURN`, `BREAK`, `CONTINUE` and faults are unwind kinds. The kernel pops
activations from the top and asks each `unwind(kind)`. The first non-`PASS`
answer wins.

Inside `FINALLY`:

- a normal `DONE` preserves the in-flight unwind and keeps unwinding;
- a `RETURN` replaces the in-flight unwind;
- a fault replaces the in-flight unwind;
- `FINALLY` still runs in every case.

`CATCH` matching and fault codes are Section 9. The machine records the
fault's code, subcode and step.

## 5. Program structure

### `Unit`

One prepared XML source after parse and link:

```text
Unit { tree, content_hash, kind, label, symbols, binding, kind_op }
```

- `tree` - the parsed `XMLform` structure.
- `content_hash` - fingerprint of the canonical source, used for snapshot
  identity.
- `kind` - the root tag of the tree, as a string (no hardcoded `<workflow>`).
- `label` - the unit's index in the `Program` source list, supplied at
  construction.
- `symbols` - the callables this unit defines or exports.
- `binding` - node id to dense op id (`-1` where a node has no registered op -
  for example the `<xrules>` container root, which is never executed).
- `kind_op` - the frozen op id of the root tag, or `-1` if the root tag is
  not a registered op.

Data documents are plain `XMLform` values carried by the machine; `Unit` is
only for program sources.

### Symbols and callables

A `Symbol{name, kind, unit, node}` names something a unit defines. The
`Program` collects them into a global callable table (`List[Callable]`, the
same four fields). `workflow`, the XRule unit (an `xrules` root or bare
`xrule` declarations) and provider kinds are one callable family.
Callable names are global across the program: duplicates are a hard
`link_check` error. Value scopes are separate: they are lexical chains, so an
inner binding shadows outer ones during lookup.

### `Program`

A `Program` is the complete assembled program:

```text
Program { units, symbols, entry_unit, entry_node, frozen, generation, content_hash }
```

It holds every linked `Unit`, the global `symbols`, the selected entry
`(unit, node)`, the frozen registry it was built against, a generation, and a
content hash covering the units, the fingerprints, the entry and the symbols.
The constructor takes no entry argument: the host selects the entry with
`set_entry(unit, node)` after construction, or it defaults to the root of the
first unit.

### `Registry` and `freeze`

`Registry` is the mutable authoring-time catalogue: `OpSpec` rows, unit kinds,
effect kinds, capabilities and native callables. Providers add to it; then
`freeze()` produces the immutable `FrozenRegistry`:

1. sort the op specs by tag (positions in the sorted table are the dense op
   ids); `register_op` stamps unset provider/version fields from the registry
   at registration time;
2. reject duplicate tags; effect names union instead (a name is the effect
   identity, so re-registering one returns the existing id);
3. assign capability bits in sorted name order (a duplicate declaration
   within one set is a hard error, in `CapabilitySet.add` and again at freeze;
   the same name declared by two providers is still one global name, one bit;
   a policy naming an undeclared capability also fails freeze);
4. build `op_table` and `op_entries`;
5. build `native_table` (duplicate native names are rejected), checking each
   native's capabilities are declared;
6. compute `op_fingerprint`, `native_fingerprint`, `effect_fingerprint`.

`FrozenRegistry` carries `op_table`, `op_entries`, `native_table`, the three
fingerprints, the frozen capability assignment (`allowed_caps`), the effect
table, and the symbol-source hooks providers register (`symbol_sources`).
Units bind against the frozen ids; a `Program` records which frozen tables it
was built against. There is no runtime discovery.

### `OpSpec` and `OpEntry`

`OpSpec` is the authoring record a provider registers:

```text
OpSpec { tag, attrs, grammar, provider, version,
         validate, eval, exec, enter, resume, unwind }
```

`OpEntry` is the frozen hot-path row: just the six function pointers, stored
in `op_entries` beside the dense `op_table`. Authoring cost is paid once at
freeze; the loop indexes the frozen table.

## 6. Activation and the unwind stack

```text
Activation { op, node, unit, cursor, s0, s1, s2, scope }
```

`op` is the cached dense op id (must equal `bind(unit, node)`), `node` is the
node id in `unit`, `cursor` is the child index, `s0..s2` are integer scratch
owned by the tag, and `scope` is a handle into the scope table. The record is
fixed size and contains no strings, values or faults. A provider that needs
more state than `s0..s2` uses the `TagCtx` blob escape hatch - a blob index
held in activation scratch - rather than widening the kernel record.

The kernel also owns the in-flight unwind:

```text
UnwindStack = List[UnwindState { kind, fault, value }]
```

with kinds `RETURN`, `BREAK`, `CONTINUE` and `FAULT` (`value` carries a
`RETURN` payload). It is snapshottable and not tag-specific.

## 7. Loading a program

Loading runs in five steps:

1. **Parse** each source once into `XMLform`.
2. **Bind and validate** (`link_and_validate` per unit): bind each node to its
   frozen op id, then run each construct's tag `validate` over the whole
   subtree (native invokables are bound and capability-checked here, at
   `INVOKE_STATIC` validation).
3. **Collect symbols** - named unit roots plus each frozen `symbol_sources`
   hook (for example the whole-tree `xrule` collector); task names are a
   workflow-runtime concern, resolved when the workflow is entered.
4. **Link check** - duplicate global callable names and symbol target
   integrity. (`CALL` target existence and `xrule` parameter binding are
   checked when the construct is entered, not here.)
5. **Select the entry** - root of the first unit by default; the host may
   call `set_entry` after construction.

The registry is frozen before binding. Malformed constructs fail loading
with a `static` error from `validate`; a node that binds to no op faults
`static` if it is ever reached. There is no runtime fallback.

## 8. The machine loop

Starting, resuming, and unwinding are the loop's three operations:

- **Start** (`_start`): a newly reached node begins with `exec`. `STAY`
  opens an activation and `enter` runs to start it; `PUSH`/`YIELD` also push
  an activation; `DONE`/`HALT`/`RAISE` complete inline (the leaf rule).
- **Resume** (`_resume_top`): when a child or effect finishes, the top
  activation's `resume` runs.
- **Unwind** (`_unwind_top`/`_unwind`): on `RAISE`, pop activations asking
  each `unwind(kind)` until one answers non-`PASS` or the stack is empty.

Each loop iteration charges one unit of fuel, checks the limits, and applies
the pending directive: `PUSH` starts the child (in the current unit, or the
unit a `CALL` selected), `DONE` pops and resumes the parent, `STAY` resumes
the same activation, `YIELD` parks the machine in `STATUS_EFFECT` with the
pending directive stored as `STAY` (so a snapshot/resume applies it exactly
once), `HALT` stops, `RAISE` unwinds, and `PASS` outside unwinding is a
`state` fault. An uncaught `Fault` ends the run as `STATUS_FAULTED`.

`MachineLimits.fuel` is the initial step budget. `run()` continues under the
current budget; `run_slice(fuel)` grants a fresh slice measured from the
current step count and resumes a suspended machine (`resume_effect`/
`resume_fault` similarly store a pending directive and re-enter the loop).
Exhaustion is `STATUS_SUSPENDED` with a `budget` fault. One fuel unit is
charged per loop iteration, and `machine.steps` counts iterations.
Suspending and resuming with `run_slice` continues the same run.
`MachineLimits` bounds fuel, `max_call_depth` and `max_output_bytes`.

## 9. Effects, faults, capabilities

### `Effect`

```text
Effect { kind, payload, seq }
```

`kind` is a dense id from the frozen effect table, `payload` is the request
tree, and `seq` orders requests. The kernel does not carry destination,
scope, generation or effect identity: the issuing tag's `resume` places the
result, and the host owns machine identity. `EffectResult` and `EffectPart`
carry results back.

### `EffectSink` and host handlers

`mxlang` itself performs no I/O. It exports an `EffectSink` trait
(`resume(Effect) -> EffectResult`, `mxlang/effect_sink.mojo`); implementations
are host code. The
machine loop does not call the sink directly: it parks with
`pending_effect` set, and host code drives resumption with
`resume_effect`/`resume_fault`. `mxlang/runner.mojo` bundles the in-process
form of that pattern (`EffectHandler` with `table()`/`handle(machine)`, plus
`InvokeHandler` and `run_case`), which is what `tools/mxrun.mojo` uses.

### `Fault`

```text
Fault { code, subcode, message, detail, line, col, tag, node, step }
```

Public base codes are fixed: `type`, `arith`, `path`, `native`, `user`,
`static`, `budget`, `limit`, `state`, `denied`, `rule`, `depth`. Five of
them are catchable - `type`, `arith`, `path`, `native`, `user`; a `CATCH`
naming any other base code fails validation as uncatchable (`code="*"` is
the one wildcard). A `CATCH` must name a `code=` (or `*`); `subcode=`
additionally constrains the match. Extensions own their subcodes, never new
base codes. There is no fault-kind registry and no silent failure.

Two internal fallbacks keep failures typed: an error raised without a
`code:` prefix is recorded under code `fault`, and a `BREAK`/`CONTINUE`/
`RETURN` that escapes every handler is recorded under code `unwind`.

### Capabilities

Capabilities are specified in [`docs/CAPABILITIES.md`](CAPABILITIES.md):
providers and invokables declare names, `freeze()` assigns dense bits
(Section 5, step 3), and the mask is enforced at validation and dispatch.
`NativeCtx(root)` confines filesystem natives to a root directory.

## 10. Natives

A native is a host function registered in the frozen `native_table` with a
fingerprint. Pure natives - `Xml.parse`, `Xml.serialize`, `Json.parse`,
`Json.stringify` - run inline (charged as part of the invoking step).
Natives that reach the host - `Fs.read`, `Fs.write`, `Fs.exists`, `Env.get`,
`Rand.int`, `Echo` - are effect invokables: `INVOKE_STATIC` parks the machine
with an `invoke` request that the host resolves through its invokable table.
Capability (`CAPS`) and effectfulness (`is_effect`) are separate axes: `Echo`
needs only `pure` yet is effectful. The interpreter only knows the frozen
native table.

## 11. Snapshots

A snapshot (version 2, `SNAPSHOT_VERSION`) stores five groups of state:

1. **Program identity** - a `units_hash` over the unit content hashes, the
   three fingerprints, the entry and the global symbols (the same ingredients
   as `Program.content_hash`), plus `entry_unit`/`entry_node`, the three
   fingerprints and `generation` as separate attributes.
2. **Machine boundary state** - status, steps, limits, `started`, the pending
   directive, the fault, and any pending effect.
3. **Runtime documents and tables** - data, `$in`, `$msg`, `$out`, the scope
   table, blobs, output text, return/call values, effect sequence, and any
   staged effect result.
4. **Activation stack** - by unit and node id: cursor, `s0..s2`, scope - and
   `op`, stored only so restore can recheck it.
5. **Unwind stack** - kinds, faults and values.

Restore rebuilds the machine from a caller-supplied `Program` (code is never
stored in the snapshot) and fails closed - raising a `state:` error - on any
mismatch: unsupported version, entry mismatch, any of the three fingerprint
mismatches, `units_hash` mismatch, or any activation whose stored `op` does
not equal `bind(unit, node)` in the restored program. Op ids, bit positions
and symbol-source hook identity are therefore never *trusted* from the
document; machine code is always rebound. `decode_machine_snapshot` also
accepts an optional `max_steps` that replaces the stored fuel budget.

A snapshot is not guaranteed readable across mxlang releases: restore
requires the exact `SNAPSHOT_VERSION` and matching fingerprints, so a version
bump may make stored snapshots unreadable. Hosts that need durability across
upgrades keep their own record of effect results as the source of truth and
replay from it.

Code is replaced by building a new Program and Machine; a snapshot is never
edited in place.

## 12. Providers and extensions

A provider contributes `OpSpec` rows, effect kinds, capability names and
fault subcodes to the registry. The composition root
(`merge_registries`, `mxlang/composition.mojo`) unions effect names,
capability declarations and symbol sources, concatenates op and native specs
(duplicates fail at freeze), and intersects the two `allowed_caps` policies.
The merged registry is then frozen once.
Extending the language never touches the kernel, the machine or the grammar.

The extensions in `mxlang/extensions/`: flat DB
statement tags (`GET_DOCUMENT`, `SCAN`, `REFERRERS`, `PUT_DOCUMENT`, `TXN`,
`CONV_OPEN`, `APPEND_MSG`, `READ_RANGE`, `CHAIN_HEAD`, `RESYNC`), actor
`SEND`/`ASK`, the `<llm>` invoke and `INVOKE_TOOL` are independent provider
tag sets, each with its own tags, capability names and fault subcodes. They
are plain values built on demand and merged by the composition root -
nothing is global, and none of them is a dependency of the kernel.

## 13. Workflow and xrule syntax

The `Workflow` and `XRule` tag sets implement these rules.

### `task`

- The only graph declaration is `<task name="...">`. The name is arbitrary and
  carries no type: a decision is just a task with an `IF` and `next` edges.
  Task names must be present and unique: entering a workflow with a nameless
  or duplicate task faults `static`.
- `<task>` is a top-level child of `<workflow>` only. Reaching a task whose
  parent is not `<workflow>` faults `static` at entry. A task body is
  statements and expressions, never another task - use `CALL` for nesting.

### Workflow shapes

Two shapes, decided by whether any task exists:

- **Block workflow** (no tasks): executable children are statements.
- **Task graph** (any task): only tasks execute and the entry selects a task;
  other top-level executable children are skipped, not run, and not an error.

Declarations (`<xrule>`) may appear in either shape and are still collected
as symbols.

### Entry

- `entry="name"` selects the start task.
- If omitted: a task named `start` if present; otherwise the only task if
  there is exactly one; otherwise a `static` fault. Document order is never
  the entry.

### `next`

- `<next to="name"/>` is an immediate goto: the rest of the task body does
  not run and loops are exited.
- A task with no `next` ends the workflow; `HALT` and `RETURN` also end it.
- `CALL` is the only construct that joins back; `next` never returns.
- Cycles are allowed and bounded by fuel.
- `<next>` to an unknown task faults `path`; `<next>` outside a workflow
  faults `state`.
- A second executed `next` while one is pending (for example in `FINALLY`
  after the body jumped) faults `state: multiple NEXT`. In normal flow the
  first `next` jumps immediately, so this only matters for unwind-time
  overrides.

### `xrule`

- `<xrules>` is an optional container, typically the root of a standalone
  rules unit. It is not required: `<xrule name=... params=...>` may appear
  anywhere in a unit, including inside a task body, mixed with statements and
  expressions.
- `<xrule>` is a declaration: on an execution path it is a no-op. Its body
  runs only when entered by `CALL`, on its own scratch document - the
  caller's scratch document is restored when the call returns or unwinds.
- Symbols are global to the program; a collector scans the whole unit tree, so
  an xrule declared inside a task is callable from other units.
- `params` are validated when the xrule is entered: every named parameter
  must be bound by a `CALL` `<ARG name=...>`, otherwise
  `static: xrule ... missing ARG ...`.
- Duplicate xrule names are a `link_check` duplicate-symbol error.

### Values, numbers, paths and the four documents

A `Value` (`mxlang/numbers.mojo`) is one tagged scalar: text, int, float or
bool. `Number` arithmetic is typed: integers are signed 64-bit
(`MIN_INT`..`MAX_INT`), overflow is an `arith` fault, and float-to-int
conversion range-checks against the same bounds. Trees are `XMLform`
documents, not values; tags convert between the two explicitly.

A path addresses nodes inside a document: `/`-separated steps of the form
`name`, `name[n]` (1-based), or `name[path]` (index read from another path,
must be positive); the final step may select an attribute with `@attr`.
The root selects the document:

| Root | Document | Writable through paths |
|---|---|---|
| *(none)* | scratch - the working document, default root | yes |
| `$this` | the same current document as a bare path | yes |
| `$in` | the input document the host supplied | no (`static` fault) |
| `$msg` | the message delivered with this run | no (`static` fault) |
| `$out` | the output document the run accumulates | yes |

Named lexical bindings (currently `CALL` `<ARG name=...>` parameters) live in
the scope table (`mxlang/scope.mojo`), a parent chain of handles walked per
lookup; they are separate from the documents above.

Per-tag attributes and grammar are generated from the registry in
[`docs/TAGS.md`](TAGS.md); the rows are emitted from the frozen `OpSpec`
table, so they cannot drift from the code.

## 14. Glossary

| Term | Meaning |
|---|---|
| `Unit` | one prepared XML source |
| `Program` | all units linked together with global symbols, entry and frozen tables |
| `Registry` / `FrozenRegistry` | mutable catalogue / immutable runtime tables |
| `OpSpec` / `OpEntry` | authoring record / frozen hot-path row |
| `Directive` | a tag's step result, applied by the kernel |
| `Activation` | one open tag invocation on the stack, fixed size |
| `Effect` | a parked request for the outside world |
| `Fault` | a typed failure with a base code and provider subcodes |
| `Machine` | the engine that runs one `Program` over one data document |
