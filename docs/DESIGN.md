# mxlang design

This is the implementation companion to the README: how the interpreter is
put together, the contract each piece honors, and where the boundary sits
between the kernel, the tags it dispatches to, and the providers that extend
it. It describes the design as it stands; exact Mojo layouts are
implementation details and the code is the final word.

**Status:** pre-1.0. Section 13 is normative for behavior; exact tag spellings
may still change.

**Why this shape.** A program that can only leave through an explicit effect
can be paused at any effect, saved as data, restored elsewhere, and replayed
from recorded effect results. Everything below - the five-thing kernel, tags
that own their behavior, frozen tables, content-hashed snapshots - exists to
keep that property true.

## Contents

1. Scope
2. Ownership: tags own behavior, the kernel coordinates
3. The kernel
4. The tag contract
5. Program structure
6. Activation and the unwind stack
7. Loading a program
8. The machine loop
9. Effects, faults, capabilities
10. Natives
11. Snapshots
12. Providers and extensions
13. Workflow and xrule syntax
14. Glossary

## 1. Scope

`mxlang` is a small, standalone, pure, tag-driven program runtime:

- input: a `Program`;
- output: a result value or a `Fault`;
- dependencies: `mxtree` only;
- no hidden I/O, no global state, no runtime process the caller does not own.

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
plugin discovery, no `Machine.edit`, no `Dialect` or `TagSpec`, and no per-tag
branches in the kernel.

### What a host can rely on

| Guarantee | Where it comes from | Test |
|---|---|---|
| No I/O or hidden global state in the interpreter | kernel invariants | `check-no-forbidden-imports`, `check-kernel-seam` |
| A parked machine round-trips through a snapshot to the same observable state | section 11 | `tests/test_snapshot.mojo` |
| Restore fails closed on any version, entry, fingerprint, content-hash or op mismatch | section 11 | `tests/test_snapshot.mojo` (fail-closed cases) |
| Capability bits depend only on the declared names, not declaration order | section 5 | `tests/test_capability.mojo` |
| The workflow language behaves as documented in section 13 | section 13 | `pixi run test-tasks` |

## 2. Ownership: tags own behavior, the kernel coordinates

The component that owns a piece of behaviour also owns the decisions about
that behaviour. The kernel coordinates execution; it does not know how an
`IF` validates its children, how a `CALL` checks its arguments, or how a
`RETURN` behaves. It dispatches to the tag's implementation and acts on the
`Directive` it gets back. If a lifecycle operation does not apply to a tag,
the tag does nothing for that operation - the kernel never invents central
logic to compensate.

The consequences shape the whole design:

- the kernel and the registry hold no tag-specific branches
  (`if tag == "IF"`, hardcoded `<workflow>`, per-tag rule tables);
- dispatch is a dense table index, never a per-step string lookup or a boxed
  trait-object vtable;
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
   the scope table or the unwind stack.
3. Activations are fixed size - no strings, no provider payloads, no
   serialization tax per step.
4. No hidden I/O and no hidden global state.
5. `op_fingerprint` and `native_fingerprint` are checked at construction and
   at restore.
6. Snapshots record unit content hashes and node ids, never op ids or bit
   positions; restore rebinds and fails closed.
7. No runtime plugin discovery: providers register, then the registry is
   frozen once.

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

`validate` is a load-time check owned by the tag. `eval` is pure and returns a
value, not a directive. `exec` runs a statement. `enter`, `resume` and
`unwind` are the activation lifecycle. There is no `exit`: `unwind` is the
single non-local exit. There is no `before`/`after` hook and no cross-tag
ordering.

A tag that does not implement an operation behaves as the correct noop for
that phase: success for `validate`, `DONE` for `exec`, `enter` and `resume`,
and `PASS` for `unwind`. The default noop `eval` returns an empty `Value`;
`eval` is simply not called outside expression position.

### `Directive`

```text
Directive { code, arg }
DONE | PUSH(child) | STAY | YIELD(effect) | HALT | RAISE(kind) | PASS
```

- `DONE` - this activation or statement finished.
- `PUSH(child)` - run the child, then resume me.
- `STAY` - keep the activation and step it again.
- `YIELD(effect)` - park the machine; resume the issuing tag with the result.
- `HALT` - stop the program.
- `RAISE(kind)` - begin unwinding with `kind` and `arg`.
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

`CATCH` matches on `code=` or `subcode=`. The machine records the fault's
code, subcode and step (`Fault` also carries node/tag/line fields, populated
by `make_fault` for embedders rather than by the loop's error path).

## 5. Program structure

### `Unit`

One prepared XML source after parse and link:

```text
Unit { tree, content_hash, kind, label, symbols, binding, kind_op }
```

- `tree` - the parsed `XMLform` structure.
- `content_hash` - fingerprint of the canonical source, used for snapshot
  identity.
- `kind` - the registered kind of the unit, taken from its root tag (no
  hardcoded `<workflow>`).
- `symbols` - the callables this unit defines or exports.
- `binding` - node id to dense op id.
- `kind_op` - the frozen op id of the root tag.

`Document` is reserved for data documents, not program sources.

### Symbols and callables

A `Symbol{name, kind, unit, node}` names something a unit defines. The
`Program` collects them into a global callable table (`List[Callable]`).
`workflow`, the XRule unit (an `xrules` root or bare `xrule` declarations) and
provider kinds are one callable family.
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
There is no privileged root document and no `main=` attribute: the entry is
set with `set_entry` (or supplied by the host) and otherwise defaults to the
root of the first unit.

### `Registry` and `freeze`

`Registry` is the mutable authoring-time catalogue: `OpSpec` rows, unit kinds,
effect kinds, capabilities and native callables. Providers add to it; then
`freeze()` produces the immutable `FrozenRegistry`:

1. normalize and sort the op specs by tag (positions in the sorted table are
   the dense op ids);
2. reject duplicate tags; effect names union instead (a name is the effect
   identity, so re-registering one returns the existing id);
3. assign capability bits in sorted name order (a duplicate declaration
   within one set is a hard error; the same name declared by two providers
   is still one global name, one bit);
4. build `op_table` and `op_entries`;
5. build `native_table` (duplicate native names are rejected), checking each
   native's capabilities are declared;
6. compute `op_fingerprint`, `native_fingerprint`, `effect_fingerprint`.

`FrozenRegistry` carries `op_table`, `op_entries`, `native_table`, the three
fingerprints, the frozen capability assignment (`allowed_caps`), the effect
table, and the symbol-source hooks providers register (`symbol_sources`).
Units bind against the frozen ids; a `Program` records which frozen tables it
was built against. There is no `Dialect`, no `TagSpec`, and no runtime
discovery.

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

with kinds `RETURN`, `BREAK`, `CONTINUE` and `FAULT`. It is snapshottable and
not tag-specific.

## 7. Loading a program

Loading is a fixed pipeline with no central special cases:

1. **Parse** each source once into `XMLform`.
2. **Bind** each node to its frozen op id (`link_and_validate` per unit).
3. **Validate** each construct with its tag's `validate` (native invokables
   are bound and capability-checked here, at `INVOKE_STATIC` validation).
4. **Collect symbols** - named unit roots plus each frozen `symbol_sources`
   hook (for example the whole-tree `xrule` collector); task names are a
   workflow-runtime concern, resolved when the workflow is entered.
5. **Link check** - duplicate global callable names and symbol target
   integrity. (`CALL` target existence and `xrule` parameter binding are
   checked when the construct is entered, not here.)
6. **Select the entry** - an explicit argument, or the default policy.

The registry is frozen before binding. Unknown tags, malformed attributes and
missing references are static faults - there is no runtime fallback.

## 8. The machine loop

One step:

1. peek the current activation;
2. a newly reached node starts with `exec`; an `exec` that answers `STAY`
   opens an activation, and `enter` then runs to start it;
3. if a child or effect finished, call `resume`;
4. charge one unit of fuel for the step and check limits;
5. apply the returned `Directive`;
6. on `RAISE`, run the unwind;
7. an uncaught `Fault` ends the run.

Applying a directive: `PUSH` pushes the child (or runs the leaf inline),
`DONE` pops and resumes the parent, `STAY` resumes the same activation,
`YIELD` parks the machine in `STATUS_EFFECT` until the caller resolves it,
`HALT` stops, `RAISE` unwinds, and `PASS` keeps unwinding.

`MachineLimits.fuel` is the initial step budget. `run()` continues under the
current budget; `run_slice(fuel)` grants a fresh slice measured from the
current step count and resumes a suspended machine. Exhaustion is
`STATUS_SUSPENDED` with a `budget` fault. Fuel is observable - one unit per
statement, loop iteration and call entry - and suspend/resume is equivalent
to an uninterrupted run; exact counts are not a contract. `MachineLimits`
bounds fuel, `max_call_depth` and `max_output_bytes`.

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

### `EffectSink`

The sink lives on the host side, not in `mxlang`: the host submits effects and
polls for results. In a host such as `mxloom` the scheduler and its
DB/actor/HTTP executors fill that role. `mxlang` itself performs no I/O.

### `Fault`

```text
Fault { code, subcode, message, detail, line, col, tag, node, step }
```

Base codes are fixed: `type`, `arith`, `path`, `native`, `user`, `static`,
`budget`, `limit`, `state`, `denied`, `rule`, `depth`. Five of them are
catchable - `type`, `arith`, `path`, `native`, `user`; a `CATCH` naming any
other base code fails validation as uncatchable. `CATCH` matches `code=` or
`subcode=`. Extensions own their subcodes, never new base codes. There is no
fault-kind registry and no silent failure.

### Capabilities

A capability is a name (`pure`, `read`, `write`, `exec`, ...). Tags declare
which capabilities they require; `freeze()` turns names into dense bits in
sorted order, and the frozen allow-mask is checked at validation and at
dispatch. `NativeCtx(root)` confines filesystem natives to a root directory.
There are no kernel `CAP_*` constants - only names and their frozen bits.

## 10. Natives

A native is a host function registered in the frozen `native_table` with a
fingerprint. Pure natives - `Xml.parse`, `Xml.serialize`, `Json.parse`,
`Json.stringify` - run inline (charged as part of the invoking step). Natives that
reach the host - `Fs.read`, `Fs.write`, `Fs.exists`, `Env.get`, `Rand.int`,
`Echo` - are effect invokables: `INVOKE_STATIC` parks the machine with an
`invoke` request that the host resolves through its invokable table. The
interpreter only knows the frozen native table.

## 11. Snapshots

A snapshot stores one program identity hash over the unit content hashes,
the three fingerprints, the entry and the global symbols, plus activations
by unit and node id - never op ids, bit positions or hook identity. Restore
rebinds the program, verifies the version, entry, fingerprints and content
hash, decodes the unwind stack and reconstructs the scope table. It fails
closed on any mismatch. There is no `Machine.edit`.

## 12. Providers and extensions

A provider contributes `OpSpec` rows and effect kinds to the registry, which
merges them and freezes once (duplicate tags and native names fail closed;
effect names and capability names union - one global name, one identity).
Extending the language never touches the kernel, the machine or the grammar.

The extensions in `mxlang/extensions/` are the working proof: `<db>`
statements, actor `<SEND>`, LLM invoke and tool invoke are independent
provider tag sets, each with its own tags, capability bits and fault
subcodes. They are plain values built on demand and merged by the composition
root - nothing is global. `mxloom` provides actors, `mxdb-pg` provides
database execution, and neither is a dependency of `mxlang`.

## 13. Workflow and xrule syntax

These are the provider-level rules implemented by the `Workflow` and `XRule`
tag sets. Behaviour is normative; exact spellings may still evolve.

### `task`

- The only graph declaration is `<task name="...">`. The name is arbitrary and
  carries no type: a decision is just a task with an `IF` and `next` edges.
- `<task>` is a top-level child of `<workflow>` only. A task inside a task is
  a `static` fault. A task body is statements and expressions, never another
  task - use `CALL` for nesting.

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
  runs only when entered by `CALL`.
- Symbols are global to the program; a collector scans the whole unit tree, so
  an xrule declared inside a task is callable from other units.
- `params` are validated when the xrule is entered: every named parameter
  must be bound by a `CALL` `<ARG name=...>`, otherwise
  `static: xrule ... missing ARG ...`.
- Duplicate xrule names are a `link_check` duplicate-symbol error.

## 14. Glossary

| Term | Meaning |
|---|---|
| `Unit` | one prepared XML source |
| `Program` | all units linked together with global symbols, entry and frozen tables |
| `Registry` / `FrozenRegistry` | mutable catalogue / immutable runtime tables |
| `OpSpec` / `OpEntry` | authoring record / frozen hot-path row |
| `Directive` | a tag's step result, applied by the kernel |
| `Activation` | one open call, fixed size |
| `Effect` | a parked request for the outside world |
| `Fault` | a typed failure with a base code and provider subcodes |
| `Machine` | the engine that runs one `Program` over one data document |
