# mxlang in a nutshell

> A tiny, safe, tag-driven runtime that runs programs, asks before touching the world, and can be extended without breaking its tiny core.

Welcome. This is the plain-English tour of the proposed `mxlang` design: what it is, why it exists, how a program runs, what each word means, and where it is honestly at today.

If you've ever used a spreadsheet, written a tiny XML, read a recipe, or been annoyed by a black-box tool doing mysterious things, you already have the intuition. `mxlang` is built around a simple promise:

**Run my program. Tell me exactly what you're doing. Stop at the boundary and ask before touching the outside world.**

---

## Contents

1. [The feeling in one page](#1-the-feeling-in-one-page)
2. [Why this exists](#2-why-this-exists)
3. [A tiny example](#3-a-tiny-example)
4. [What runs today vs what is proposed](#4-what-runs-today-vs-what-is-proposed)
5. [The kernel: only five things](#5-the-kernel-only-five-things)
6. [A tag owns its own meaning](#6-a-tag-owns-its-own-meaning)
7. [The smallest language an agent can trust](#7-the-smallest-language-an-agent-can-trust)
8. [Directives: tiny slips, not rewiring](#8-directives-tiny-slips-not-rewiring)
9. [Activation: a tiny stack card](#9-activation-a-tiny-stack-card)
10. [Unwinding: returns, breaks, continue, faults, finally](#10-unwinding-returns-breaks-continue-faults-finally)
11. [Programs, units, callables, symbols, and entry](#11-programs-units-callables-symbols-and-entry)
12. [The registry, op table, freeze, fingerprints, and no string matching](#12-the-registry-op-table-freeze-fingerprints-and-no-string-matching)
13. [Effects: the polite knock on the outside world](#13-effects-the-polite-knock-on-the-outside-world)
14. [Natives: pure host helpers](#14-natives-pure-host-helpers)
15. [Faults: clear incident reports, not mysterious crashes](#15-faults-clear-incident-reports-not-mysterious-crashes)
16. [Capabilities: permits, not vibes](#16-capabilities-permits-not-vibes)
17. [Providers: add a car without rebuilding the track](#17-providers-add-a-car-without-rebuilding-the-track)
18. [Snapshots: photograph the machine, restore safely](#18-snapshots-photograph-the-machine-restore-safely)
19. [Fuel: no infinite loops, replay-friendly budgets](#19-fuel-no-infinite-loops-replay-friendly-budgets)
20. [`before` / `after`: useful, but narrow](#20-before--after-useful-but-narrow)
21. [Agent guardrails](#21-agent-guardrails)
22. [Oracle-first, proof-gated building](#22-oracle-first-proof-gated-building)
23. [The whole story in one train](#23-the-whole-story-in-one-train)
24. [Glossary](#24-glossary)
25. [Honest status](#25-honest-status)
26. [One last picture](#26-one-last-picture)

---

## 1. The feeling in one page

Imagine handing a small, careful coworker a recipe written in XML.

The coworker:

- reads it;
- checks it before starting;
- runs each step in order;
- keeps a tiny stack of "what am I inside of?";
- never secretly calls a database, sends a message, reads your disk, or asks an LLM;
- instead **stops and asks a host** for anything outside;
- gets an answer back;
- continues;
- reports a result or a clear fault;
- can be paused, photographed, and restored if everything still matches.

That coworker is **`mxlang`**.

A program isn't a big Python script with hidden state. It's a set of **XMLform** documents with known **tags**. A tag isn't just a label; it's a small self-contained operation. It knows whether it's valid. It knows what happens when it starts, when a child finishes, when something comes back, and when an abort passes through. It returns a tiny instruction slip. The kernel just follows the slips.

The kernel is deliberately boring. That's the point.

---

## 2. Why this exists

Today, `mxcore` is a useful shipped MVP, but it's one bundle: interpreter + database bridge + actor scheduler + service loader + host + persistence + HTTP. That's convenient, but it makes the core harder to prove and extend.

`mxlang` asks a cleaner question:

**Can we separate a tiny pure language kernel from everything that touches the world?**

So:

- `mxlang` is the **safe interpreter**.
- `mxcore` becomes **assembly** on top.
- Databases, actors, services, persistence, HTTP, LLMs are **providers/effects**, not kernel magic.
- `mxtree` is the small XML/JSON foundation. `mxlang` should depend only on that.

This is not "carve `mxlang` out of `mxcore`." It's **build the runtime we actually want**, reusing current `mxcore` behavior as evidence, not as a contract. If a shape is wrong for a standalone runtime, we change it.

---

## 3. A tiny example

Here's a program:

```xml
<workflow name="greet" version="1">
  <SET path="greeting"><TEXT>hello</TEXT></SET>
  <PRINT>
    <CONCAT>
      <GET path="greeting"/><TEXT>, </TEXT><GET path="name"/>
    </CONCAT>
  </PRINT>
  <RETURN><GET path="greeting"/></RETURN>
</workflow>
```

Read it like this:

- `<workflow>` is a known callable kind, not a secret kernel root.
- `<SET>` writes a value into scope. Its `validate` checks `path`. Its `exec` changes data.
- `<GET>` reads a value. Its `eval` returns a value.
- `<CONCAT>` combines values.
- `<PRINT>` appends to the machine's output text; the host decides what to do with it.
- `<RETURN>` starts a normal "return" unwind, which the enclosing callable handles.

Input data is separate:

```xml
<data><name>world</name></data>
```

Data documents are not program units. Program source = **unit**. Runtime tree = **document**.

---

## 4. What runs today vs what is proposed

This doc separates **shipped**, **sibling repos**, **target**, and **open**.

### Shipped today

`mxcore` has a working MVP: linear workflows, XRules/recursion, graph mode, `TRY/CATCH/FINALLY`, fuel, effects `<message>`, `<invoke>`, `<db>`, `<SEND>`, `<INVOKE_STATIC>`, DB bridge, actors, service loader/boot, durable host, `mxhost`, `mxrun`, real PostgreSQL. Current `mxcore` depends on `mxtree`, `mxpersist`, `mx-http`, and `mxdb-pg` -- not `mojobox` -- and still bundles `mxcore.core`. It does not yet import `mxlang`.

`mxlang` has cut over to the target kernel: `Program`/`Machine`/`Effect`, the `Activation` loop, `TagCtx`, frozen op/native tables, and the `Workflow`/`XRule` providers. The legacy `Doc`/`Frame`/`Control` engine, graph mode, the rules document, and `SEND` are removed. The `CAP_*` vocabulary now lives in `mxlang/capability.mojo`; snapshot round-trip and named result parts are not landed.

### Sibling repos, not cross-verified

`mxlang`, `mxtree`, `mxpersist`, and `mx-http` are sibling repos pinned by revision. `mxtree` and `mxpersist` are now dependencies of `mxcore`/`mxdb-pg`; `mxlang` is not wired into `mxcore`. `mxlang` runs the target kernel with its own green suite, but it is not cross-verified against `mxcore`'s corpus. The spikes under `mxlang/spikes/` run, but they are **proof snippets**, not normative semantics or the full baseline.

### Target

The proposed pure `mxlang`: small kernel, self-validating tags, `Unit` + `Program`, callable unification, `Directive`, `Activation`, `UnwindStack`, slim `Effect`, frozen op/native tables, fingerprints, named capabilities, provider extension, oracle-first hardening, `mxactors` as provider, `mxcore` assembly-only.

### Still open

Some details are honestly unsettled: `FOREACH` mutation semantics, native fuel unit, directive payload representation, node packing width, extra slot escape hatch, `SEND` syntax/routing split, `mxdb` name, `mxactors` split timing, persistence boundary details, durable DB-effect journaling, worker offload, snapshot details beyond fail-closed restore, etc.

---

## 5. The kernel: only five things

This is the deepest idea. **Everything else is a tag.**

The kernel owns only:

1. **The execution loop.** Keep stepping until done or faulted.
2. **The activation stack.** Open work, innermost first.
3. **The scope/value table.** Where names and values live.
4. **Effect parking and resumption.** Pause, ask outside, resume.
5. **Fuel and faults.** Budget + standard incident report.

The kernel does **not** know `IF`, `SET`, `GET`, `CALL`, `TRY`, `workflow`, `xrules`, `GET_DOCUMENT`, `SEND`, or any tag name. It doesn't know document kinds by name. It doesn't do I/O. It doesn't know about databases, actors, HTTP, LLMs, or persistence. It doesn't understand a capability name; it just checks a bit.

Why this matters: **new tags don't require kernel surgery.**

---

## 6. A tag owns its own meaning

A **tag** is one concrete uppercase code name in a unit, like `IF`, `SET`, `GET`, `RETURN`, `GET_DOCUMENT`, `SEND`. Tags are resolved once to dense integer **op ids**.

A tag is described by an **`OpSpec`**. Think "one row in the tag registry."

Today's `mxlang::OpSpec` has: `tag`, `attrs`, `grammar`, `validate`,
`eval`, `exec`, `enter`, `resume`, `unwind`.

The target adds fields that are not all in code yet: `pos` (statement,
expression, unit, clause), `activation_slots` (0-3), `caps` (named
permissions), `effects` (effect kinds it may emit), and loader facts such as
`root`, `opaque_children`, `opens`, `needs`.

### What `validate` means

At load time, before running, each construct checks itself:

- Are my attributes allowed and correctly typed?
- Are my children allowed, ordered, complete?
- Do my references point to real things?
- Are names unique?
- Do callables have matching arity/param names?
- Do task and `next` targets exist?
- Are capabilities allowed?

There are no central special cases like "only `workflow` can be root" or "`LITERAL` is special" or "`WHILE` is special." A **generic walker** can walk the tree, but the **tag owns the check**.

### What `enter` / `resume` / `unwind` mean

- **`enter`**: "I just opened; what do I set up?"
- **`resume`**: "My child/effect finished; what now?"
- **`unwind`**: "Something is unwinding; do I handle it?"

A tag never mutates the stack directly. It returns a **`Directive`**.

---

## 7. The smallest language an agent can trust

`mxlang` is general-purpose like a small JVM/CPython, but pure. It can run a workflow, a callable library, a graph, or a provider-added kind. It doesn't privilege `<workflow>`.

The runtime input isn't "a workflow plus optional rules." It's **`Program`**.

A **`Program`** is the linked image.

**Today** it is:

```text
Program {
  units: List[Unit],
  symbols: List[Callable],
  entry_unit,
  entry_node,
  frozen: FrozenRegistry
}
```

`FrozenRegistry` carries the dense op table, native table, fingerprints,
allowed capability mask, effect names, and symbol sources.

**Target** shape:

```text
Program {
  units: List[Unit],
  symbols: global callable table,
  op_table: frozen dense operation table,
  native_table: frozen pure host-function table,
  op_fingerprint,
  native_fingerprint,
  default_entry?
}
```

No `Registry` field inside `Program`. Registry is **authoring**; frozen tables are **runtime**. No `Compiled` name. No `main=`. No `Task` type. No `Doc`. No `Module`. No `Frame`. No `Signal`. No `Dialect`. No `TagSpec`. No `DOC_RULES`. No `rule_defs`. No `graph_mode`. No `check:Int`. No `Machine.edit`. No kernel `CAP_*`.

---

## 8. Directives: tiny slips, not rewiring

A tag returns only:

```text
Directive { code, arg }

DONE
PUSH(child)
STAY
YIELD(effect)
HALT(value)
RAISE(kind)
PASS
```

Meaning:

- **`DONE`**: this activation/statement is finished.
- **`PUSH(child)`**: run this child next; resume me after.
- **`STAY`**: keep me and step again; loops.
- **`YIELD(effect)`**: park me for the host; resume me with the result.
- **`HALT`**: stop the whole program.
- **`RAISE(kind)`**: begin non-local exit (`RETURN`, `BREAK`, `CONTINUE`, fault).
- **`PASS`**: from `unwind`, "not mine; keep unwinding."

The kernel applies the slip. Tags don't rewrite `Machine`.

### Leaf rule

A leaf that can finish immediately runs **inline**. No activation is pushed for a simple leaf. A temporary activation exists only when the leaf **yields an effect**, because something must remember who to resume.

---

## 9. Activation: a tiny stack card

An **`Activation`** is one open piece of work. In the shipped `mxcore.core`
interpreter the equivalent record is **`Frame`**: about 20 fields that grew into
a union of every construct's private state (document id, cursor, optional XML
payloads, strings, booleans, scope id, and so on).

`mxlang` replaces that with a fixed-size card of **eight integers**:

```text
Activation {
  op,      // dense op id; must equal bind(unit, node)
  node,    // node id inside `unit`
  unit,    // which Unit owns `node`
  cursor,  // next child index for block-like tags
  s0,s1,s2,// integer tag-owned scratch
  scope    // handle into the scope table
}
```

No strings in slots. No `Value`. No `Fault`. No callbacks. No provider blob.
`Value` and `Fault` live in the scope table or the unwind path. This makes
clone/compare/snapshot cheap and avoids provider serialization tax.

If a provider needs more than three integer slots, it uses an escape hatch (a
blob table keyed by activation), not a wider kernel record.

### 9.1 A real walk-through: push, cursor, pop

This is the whole idea on one small program:

```xml
<workflow name="demo" version="1">
  <task name="start">
    <SET path="n"><NUM>1</NUM></SET>
    <INVOKE_STATIC name="Echo" into="echoed"><TEXT>&lt;hello/&gt;</TEXT></INVOKE_STATIC>
  </task>
</workflow>
```

Input data is `<data/>`. Stack notation below is bottom on the left, top on the
right.

| # | Work at the top | Handler returns | Kernel does | Stack after |
|---|---|---|---|---|
| 1 | `workflow` root | `exec` -> `STAY`; `enter` opens scope `S1`, binds `task:start`, returns `PUSH(task)` | pushes the workflow card, starts the task | `workflow(s0=S1)` |
| 2 | `task` | `exec` -> `STAY`; `enter` sets `cursor=0`, returns `PUSH(SET)`, cursor becomes `1` | pushes the task card, starts `SET` | `workflow`, `task(cursor=1)` |
| 3 | `SET` | writes `n=1`, returns `DONE` | leaf finishes inline; no card pushed; resumes the task | `workflow`, `task(cursor=1)` |
| 4 | `task` resume | `cursor` is `1`, so `PUSH(INVOKE)`, cursor becomes `2` | starts `INVOKE` | `workflow`, `task(cursor=2)` |
| 5 | `INVOKE_STATIC` | emits `<invoke>`, sets `s0=1`, returns `YIELD` | pushes the invoke card, parks the machine | `workflow`, `task`, `invoke(s0=1)` |
| 6 | host | resolves the effect, calls `resume_effect` | sets pending `STAY` | unchanged |
| 7 | `invoke` resume | writes `echoed`, clears `s0`, returns `DONE` | pops the invoke card, resumes the task | `workflow`, `task(cursor=2)` |
| 8 | `task` resume | `cursor == child count`, returns `DONE` | pops the task card, resumes the workflow | `workflow` |
| 9 | `workflow` resume | closes `S1`, returns `DONE` | pops the workflow card; stack empty | empty, program done |

What this picture is saying:

- **The kernel drives.** Tags never push or pop themselves; they return a
  `Directive`, and `Machine.run` applies it.
- **`cursor` belongs to the block, not the child.** `seq_resume` reads the
  block's own cursor, increments it, and pushes that child. A child activation
  has its own cursor.
- **A leaf is not automatically a card.** `SET` finished immediately, so it was
  inline. `INVOKE_STATIC` yielded an effect, so it needed a card to remember
  where to resume.
- **`s0..s2` are tag scratch.** The workflow uses `s0` for its scope handle;
  the invoke uses `s0` to remember that it is waiting for a result.
- **`scope` is a handle, not the values.** The values live in `ScopeTable`.
- **`unit` matters.** Node ids are local to one `Unit`; the unit index says
  which program tree a node id belongs to.
- **`op` is a dense table index.** It must match `bind(unit, node)`.

A loop shows the same cursor rule: a `WHILE` activation stays open, but each
iteration pushes a fresh `BODY` activation whose cursor starts at `0`. The body
counts its own children; the `WHILE` card does not borrow that cursor.

### 9.2 Who drives what

| Piece | Job |
|---|---|
| `Machine.run` | the only driver: applies directives, pushes/pops cards |
| `Directive` | the control-transfer slip (`DONE`, `PUSH`, `STAY`, `YIELD`, `HALT`, `RAISE`, `PASS`) |
| `OpSpec` handlers (`exec`, `enter`, `resume`, `unwind`) | tag-owned logic |
| `Activation` | per-open-work state |
| `TagCtx` | shared toolbox: scope, unit, eval, paths, effects, results |
| `ScopeTable` | values and scope handles |
| `Program` / `Unit` | code trees, node -> op bindings, symbols, entry |
| `FrozenRegistry` | frozen op/native tables, fingerprints, allowed caps |
| host / `EffectHandler` | resolves effects (natives, messages, DB, HTTP) |

### UnwindStack

The target keeps an **`UnwindStack`**:

```text
List[UnwindState{ kind, fault, value }]
```

It carries the in-flight `RETURN`/`BREAK`/`CONTINUE`/fault while popping
activations. It has one codec and is snapshot-able. It is not stuffed inside
`Activation`.

The contract exists in `mxlang/unwind.mojo`, but the current loop passes the
unwind `kind` directly through `Machine` and does not yet maintain an
`UnwindStack`. That integration is target work.

---

## 10. Unwinding: returns, breaks, continue, faults, finally

Non-local exits are one mechanism.

- `RETURN` unwinds to enclosing callable.
- `BREAK` unwinds to enclosing loop.
- `CONTINUE` unwinds to next loop iteration.
- Fault unwinds until caught or program ends.

Kernel pops activations from the top asking `unwind(kind)`. First handler that doesn't `PASS` wins.

### `FINALLY`

- Normal `DONE` inside `FINALLY` preserves in-flight state and keeps unwinding.
- `RETURN` inside `FINALLY` replaces in-flight state.
- Fault inside `FINALLY` replaces in-flight state.
- `FINALLY` still runs; no silent failure.

### Fault attribution

**Target:** the kernel records the `PUSH` argument node before `exec`/`eval`, so faults report the innermost leaf/expression, not the parent. Today `Fault` has `node/tag/line/col` fields, but the loop only sets `code`, `message`, and `step`.

---

## 11. Programs, units, callables, symbols, and entry

### Unit

A **`Unit`** is one parsed program source.

Today:

```text
Unit {
  tree,
  kind,       // root tag name
  label,      // unit index
  symbols,    // exported names
  binding,    // node id -> dense op id
  kind_op     // dense op id of the root tag
}
```

The target shape is `{ tree, kind, binding, symbols, name? }`; the extra
current fields are bookkeeping that may disappear.

A unit is **not** a `Program`. `Document` is reserved for data documents. A unit kind isn't a privileged root.

### Callable

A **callable** is a named thing you can invoke. `workflow`, `xrule`, provider kinds share one callable family. `workflow` is a callable whose body is a statement sequence. `xrules` is a unit kind exporting named `xrule` callables. A bare `xrules` library can run if entry points at one callable.

### Symbol

A **symbol** is a resolved name. Callables are global. `next to=` targets are local to enclosing callable, including nested blocks. Duplicate global = hard error. Local colliding with global = hard error; no shadowing.

### Entry

Target: entry is an **argument** (`Machine(entry=...)`, `mxrun --entry`). No
`main=`. Default: unique callable -> unique workflow -> error.

Today `Program` sets the entry to the first unit's root (`entry_unit`,
`entry_node`) and exposes `set_entry`; `Machine` and `mxrun` do not yet take an
entry argument.

### Loading pipeline

Target:

1. parse
2. resolve references
3. per-construct `validate`
4. `link_check` cross-node facts
5. bind nodes + callables
6. select entry

Today `Program` parses units, calls `link_unit` (bind), `validate_unit`, then
`link_check` over collected symbols; entry selection is the first root.

No `validate_program` special case. No `validate_rules` special case. No `is_node_tag`. No `Registry.checks`. No `check:Int`. No `before/after` load ordering tricks. `link_check` handles arity, param-name equality, target existence, collisions.

---

## 12. The registry, op table, freeze, fingerprints, and no string matching

A **`Registry`** is mutable while providers register `OpSpec`s. Then
**`freeze()`**.

Today it:

- copies and sorts `OpSpec`s by tag;
- rejects duplicate tags;
- uses the sorted position as the dense op id;
- copies the native table;
- computes `op_fingerprint` from tag/attrs/grammar;
- computes `native_fingerprint` from the allowed capability mask;
- copies effect names, symbol sources, and `allowed_caps`.

Target adds: reject duplicate kind/effect/capability names, assign capability
bits sorted by name into a frozen capability table, fingerprint that table too,
and make the result strictly immutable.

**Hot path uses dense integer index.** No per-step string lookup. No boxed trait-object dispatch. Mojo traits are **registration-time only**. No runtime plugin discovery. No `Dialect`. No `TagSpec`. No `Compiled`.

**Mojo constraints:** thin function pointers on type aliases; concrete function types; no captures; named module-level `def`s; no `Machine[Registry]`; no runtime vtable over unknown types. Registration can be trait-pack compile-time, but runtime dispatch is table indexing.

**Fingerprint rule (target):** `Machine` checks `op_fingerprint` +
`native_fingerprint` at construction and restore. A changed registry/native
table fails closed. Today the fingerprints are computed and exposed on
`Program`, but `Machine` does not verify them yet.

**Op-cache invariant (target):** `op == bind(unit, node)` for the current unit
content hash.

---

## 13. Effects: the polite knock on the outside world

`mxlang` does **no hidden I/O**. A tag can't secretly read a file, write a DB, send a message, call an LLM, sleep, or use randomness. It emits an **`Effect`**, parks, host resolves, kernel resumes.

Slim `Effect`:

```text
Effect { kind, payload, seq }
```

- `kind`: dense id, not string.
- `payload`: request tree, e.g. `<message>`, `<invoke>`, `<db>`.
- `seq`: order within machine.

Removed from kernel: `into`, `scope`, `generation`, `effect_id`. The issuing tag's `resume` places the result. Host knows machine/generation identity. Kernel offers graft/write helpers.

Results:

- `EffectResult`: `VALUE | TREE`, value, optional tree, `parts`.
- `EffectPart`: named result part, e.g. `before`, `before_found`, `before_rev`.

State: `STATUS_EFFECT`, then `machine.resume(EffectResult)` or `machine.resume_fault(...)`. `mxlang` never performs I/O.

### `EffectSink`

Host-side `submit` + `poll`. It folds database executor, message handler, native invoke, `DocStoreExecutor`, `NoDbExecutor`, actors, `mxrun`, HTTP, LLM. `mxlang` imports no `DocStore`. `mxactors` is a provider; scheduler is host. No long `if/else`; table/registry dispatch.

Today the `EffectSink` trait exists in `mxlang/effect_sink.mojo`, but no host is integrated through it yet.

### DB tags are provider tags

`GET_DOCUMENT`, `PUT_DOCUMENT`, `SCAN`, `REFERRERS`, `TXN` belong to a DB provider. They emit `<db>` effects. A provider tag can validate itself without a `DocStore`. `GET_DOCUMENT` never touches `DocStore` directly. Fixed faults + subcodes survive `TRY/CATCH`.

Today those tags live in `mxcore`, not `mxlang`; `mxlang` proves only the generic invoke path.

### Actor tags are provider tags

`SEND`, `REPLY`, `EMIT` belong to `mxactors`, not `mxlang` standard. `mxlang` standard tags don't know actors. `mxactors` contributes `OpSpec`s + effect kinds + `EffectSink`. No kernel changes.

---

## 14. Natives: pure host helpers

A **native** is a pure host function callable from an expression or `INVOKE_STATIC`-style tag, e.g. `Json.parse`, `Xml.get`. Natives live in a frozen runtime table of thin function pointers. Own `native_fingerprint`.

- Pure natives run inline.
- Fuel charged by input size.
- I/O/nondeterministic natives are **effects**, not natives.
- `INVOKE_STATIC` remains standard generic effect call.
- Today the frozen native table is an `InvokableTable`; the target is a runtime table of thin pointers, not a boxed trait-object dispatch.
- `mxlang` stays deterministic/replayable.

---

## 15. Faults: clear incident reports, not mysterious crashes

A **`Fault`** is `{code, subcode, message, detail, line, col, tag, node, step}`. Nothing fails silently.

### Fixed base codes

- `type`
- `arith`
- `path`
- `native`
- `user`
- `static`
- `budget`
- `limit`
- `state`
- `denied`
- `rule`
- `depth`

Catchability is property of base code. `TRY/CATCH` catches `type`, `arith`, `path`, `native`, `user`; `CATCH code=...` + `CATCH subcode=...` narrows. `FINALLY` still runs. Extensions **own subcodes**, not new base codes. No fault-kind registry. `mxdb` uses `native` + `conflict`, `missing`, `integrity`, `transient`, `indeterminate`, `invalid`. No extension can make non-catchable catchable or catchable non-catchable.

---

## 16. Capabilities: permits, not vibes

A **capability** is a named permission a tag or effect requires, e.g. `read`,
`write`, `net`, `ipc`, `db-read`.

**Today** the standard names and bits live in `mxlang/capability.mojo`
(`pure=1`, `read=2`, `write=4`, `exec=8`, `net=16`, `ipc=32`). `CapabilitySet`
parses names, and the kernel compares integer masks with
`caps_allows(required, allowed)`. `mxcore` still has a parallel set of `CAP_*`
constants, including DB bits, until the kernel cutover.

**Target** is names at every boundary: manifests and tags declare names, bits
are assigned at freeze sorted by name, and the kernel sees only the frozen
mask. The kernel contains no `CAP_*` constants and does not know what a name
means. Policy is injected centrally by the assembly host.

`NativeCtx` confinement stays. No hidden service. Secrets not in kernel.
Snapshots store content hashes and node ids, not bit positions.

See [`CAPABILITIES.md`](CAPABILITIES.md) for the full model and extension
rules.

---

## 17. Providers: add a car without rebuilding the track

A **provider** contributes `OpSpec`s and effect kinds before execution. Registry `merge(StdTags, DBTags, ActorTags, ...).freeze()`. Hard duplicate error. No kernel edit. No `Machine` change. No grammar change. No `check:Int`. No `Dialect`. No context handle. No `AnyProvider`. No segment range.

**Provider context.** `validate` gets load facts through facts bag. Runtime state via effects. No provider context mechanism. `mxlang` itself proves `GET_DOCUMENT` doesn't touch `DocStore`.

**Dependency direction target:** `mxtree` has no `mx*` dependency.
`mxlang` -> `mxtree` only. `mxpersist` -> `mxtree`. `mx-http` -> `mxtree`.
`mxdb-pg` -> `mxpersist`,`mxtree`, not `mxlang`. `mxactors` -> `mxlang`,
`mxtree`, not DB/persistence. `mxcore` assembly -> `mxlang`,`mxactors`,
`mxpersist`,`mx-http`, app-injected `mxdb-pg`.

**Today** `mxcore` -> `mxtree`,`mxpersist`,`mx-http`,`mxdb-pg`; it does not
import `mxlang` or `mxactors` yet. `mxdb-pg` -> `mxpersist`,`mxtree`. No cycles;
nothing depends on `mxcore`; `mxcore` is not interpreter/persistence/SQL.
`mojobox` is retired from these repos. `mxdb-mongo` is deferred. No `mxwork`.

---

## 18. Snapshots: photograph the machine, restore safely

**Target, not implemented in `mxlang` today.** Pause/serialize/restore. Store
**unit content hash + node ids**, not op ids, not capability bit positions, not
hook identity. Restore re-binds. Fails closed. No silent rebinding.
`op == bind(unit,node)`. Fingerprints checked. `UnwindStack` codec. Scope
table snapshot. No `Machine.edit`; a new `Program` generation at an activation
boundary. `test_edit_keeps_cursor_identity` is Track-A-only on current
`mxcore.core`, not required on target `mxlang` because `Machine.edit` is
removed.

---

## 19. Fuel: no infinite loops, replay-friendly budgets

Fuel is **observable behavior**, not a hidden exact count. One unit per
statement executed, per loop iteration, per call entry. Budget tests assert
**suspend-and-resume equivalence**, not exact numbers.

**Today** `mxlang` sets `max_steps` when the `Machine` is constructed and
`run()` continues until done or `SUSPENDED` + `budget`. The shipped `mxcore`
machine instead takes fuel per `run(fuel)` call and overwrites the budget each
call. The target is one explicit budget contract shared across hosts.
`mxrun`/`mxcore` add limits (`max_output_bytes`, `max_call_depth`,
`MachineLimits`, etc.). Native pure calls charge fuel. No unmeasured perf
claims; measured baseline.

---

## 20. `before` / `after`: useful, but narrow

This is the sharp little finding, made simple.

### Today

No current code in `mxlang` or `mxcore.core` has `OpSpec.before`/`after`: the
`LegacyOpSpec` hook path is gone, and `mxlang::OpSpec` is
`tag/attrs/grammar/validate/eval/exec/enter/resume/unwind`. There is no
`Machine.before/after` either. Everything below is about reintroducing a
narrow hook on the target, if a concrete need appears.

### Target

The target **drops** `before`/`after`. Not because it can't work; because unrestricted it reopens hook soup. But reintroducing is:

- **A. trivial as-is** (~30-50 lines, one file, no behavior change).
- **B. easy narrowly on target `mxlang`.**
- **C. hard if cross-tag ordering / mutation / effects / `Directive` override / AOP.**

### Safe narrow form if needed

- `OpSpec.before/after`, not `Machine.before/after`.
- `-> None`.
- Fixed `before->exec->after`.
- Own `Activation` slots / own scope only.
- No effects / `YIELD`.
- No `Directive` override; veto by `raise`.
- No cross-tag ordering.
- Statements-only or explicitly say expressions too.
- Include hook presence in `op_fingerprint`.
- Snapshots store `bind(unit,node)`, not hook identity.
- Independent of `validate`/`link_check`.
- Not conflated with `check:Int` removal.
- Prefer implement inside `enter`/`exec`/`resume`.
- Re-add only for concrete cross-cutting needs: tracing, fuel, capability logging, instrumentation.
- Better homes for observability: `EffectSink`, effects, `UnwindStack`, trace effect, actor journal.

---

## 21. Agent guardrails

When an AI agent or provider edits `mxlang`, or builds `mxactors`/agentic workflows, read this as a checklist.

**Gate.** No agent work on unproven kernel. M1.5 + M2 first. Don't "fix" current code toward target before gate. Enforce, don't just read.

**Kernel.** Pure. 5 things. No `if tag=="X"`. No kind names. No hidden I/O/globals. `mxlang` pure. Effects for side effects. No `mxactors` inside `mxlang`. No `mxwork`.

**Tag.** Own `validate`/`enter`/`resume`/`unwind` + `exec`/`eval`. Return `Directive`. No `Machine`/grammar edit. No `Machine.edit`, `Machine.before/after`, `exit`, `check:Int`. `match`/tables; no spaghetti.

**`before`/`after`.** Dropped in target; narrow Level B only; never Level C. See section 20.

**Program.** `Program`/`Unit`. `Document`=data. `Registry`->frozen op table. `op_fingerprint`+`native_fingerprint`. `op==bind(unit,node)`. No privileged root. No `main=`. No `Compiled`. No `Task`. No `Module`. No `Doc`. No `Dialect`. No `TagSpec`. No `DOC_RULES`. No `rule_defs`. No `graph_mode`. No `Registry.checks`. No `check:Int`. No `stmt`+`expr` split. No `before/after` in target. `link_check`. No `mxdb-mongo`. No `mxwork`.

**Effects/faults/caps.** Slim `Effect`. No `into/scope/generation/effect_id`. `EffectResult`/`EffectPart`. `EffectSink`. Fixed base faults + subcodes + `CATCH subcode=`. Caps names->bits. No kernel `CAP_*`. `NativeCtx`. No provider context. `INVOKE_STATIC`. No hidden I/O. No unmeasured perf claims. Snapshot fails closed.

**mxactors.** Provider. No kernel changes. `SEND`/`REPLY`/`EMIT`. `mxlang` not actors. `mxactors` dep rules. No `Machine.before/after`. Fault-tolerant; no silent failure; retry/dead-letter; no double-apply; idempotency; durable inbox/outbox. LLMs = `EffectSink`/`Invokable`/`mx-http`.

**Quality.** No spaghetti. `match`/tables. No long `if/else`. Minimum working. Proof-gated. One tag/concept per commit. Conformance corpus + dependency guard + no kernel edits + `test-spikes` + `mxcore check`. `mxlang/spikes/` Track-B proof, not normative semantics. `mxcore` evidence, not spec. `docs/VISION.md` single source. **Guardrails are prose unless enforced by tests.**

---

## 22. Oracle-first, proof-gated building

No blind rewrite. Current engine is **oracle**.

### M0 — Preserve MVP

Keep `mxcore` green. No rewiring. No in-place split. No behavior change while extracting.

### M1 — `mxlang` standalone + unbreakable

**Track A — oracle, first, blocking.** Portable conformance corpus. Same cases run `mxcore.core` first, then `mxlang`. Compare result/status/fault code+subcode+line+col+tag; message only pinned; budget suspend-and-resume. Sources: `mxlang` tests; `mxcore` pure `test_core`; `test_graph`; 62 golden; 27 tasks; pure `test_regress`; native-gated/effect cases with test resolver. Record baseline throughput, push counts, fault counts. Dependency guard. Build/test alone with only `mxtree`. Settle fuel, `FOREACH`, native fuel. **Gate:** corpus green old engine; numbers recorded; semantics written. `mxdb-mongo` out of scope.

**Track B — spike, parallel.** Tiny kernel spike proving `FINALLY`+unwind, `CALL` scope, `RETURN`/`CONTINUE`, `FOREACH`, graph next, inline leaf, leaf-that-yields. `mxlang/spikes/`: `spike_kernel`, `spike_registry`, `spike_frame_cost`. Real-machine measurements, not made-up 100ns claims. **Gate:** identical results differential set. **Proof, not normative semantics.**

**Rewrite — one tag/concept per commit, corpus green each commit.**

1. Additive `OpSpec` + registry freeze + `op_fingerprint`.
2. `Activation` + `Directive` + `UnwindStack`; loops -> `CALL` -> `TRY` -> graph.
3. Slim `Effect`.
4. `Unit`/`Program`; entry; callable unification.
5. Declarative attrs + `symbol:<kind>` + `link_check`.
6. Native table + fuel.
7. Provider proof: `GET_DOCUMENT` + message tag; no context; subcodes; no `DocStore`.
8. Baseline rerun + snapshot round-trip + docs. Dependency guard + pure `mxrun`.

### M1.5 — consistency + performance gate

Steps 1-8 green; throughput >= baseline; guard green; docs match verified surface; snapshot round-trip; no silent semantic improvements; re-baselined tests listed. **M2 blocked until sign-off.**

### M2 — prove extension mechanism

Registry merge/freeze; one DB tag + one message tag no kernel change; provider proof no context; subcodes through `TRY/CATCH subcode=`; no throughput regression.

### M3+ — rest

`mxdb`, `mxactors`, `mxcore` rewiring assembly-only, k8s, LLM adapters, `mxdb-mongo` deferred. `mxpersist` is already seeded and adopted. Propagation: dependency committed->pushed->pin->test->commit->push; rev bump; `mxcore check`, `mxdb-pg n-all`, `mx-http`, real-PG `_test`, `mxhost`, `mxrun`.

---

## 23. The whole story in one train

A **tiny train**.

- **Kernel** = track + conductor + stack clipboard + "ask helper" bell + fuel gauge + incident procedure.
- **Tag** = car with its own rulebook. It checks itself, starts, resumes, unwinds, and hands a tiny slip. Never rewires track.
- **Directive** = slip: `DONE`, `PUSH`, `STAY`, `YIELD`, `HALT`, `RAISE`, `PASS`.
- **Activation** = tiny stack card. `UnwindStack` = pile of "what am I unwinding?".
- **Program** = assembled train. `Unit` = one car/blueprint. `symbols` = name list. `op_table` = locked timetable. No car is secretly "main." You say where to start.
- **Provider** = adds car type without rebuilding track.
- **Effect** = request to helper outside. Park, ask, resume.
- **EffectSink** = helper dispatcher.
- **Fault** = standard incident report. `FINALLY` cleanup. `CATCH` handling.
- **Capability** = permit on ticket. Kernel checks bit, doesn't know name.
- **Fuel** = gas gauge. No infinite loop. Resume safe.
- **Snapshot** = photograph; restart only if everything matches. No silent renumbering.
- **Oracle-first** = prove current engine; rebuild car by car; same corpus green; baseline; safety inspection.
- **Guardrails** = printed checklist for agents. **Proof** = tests + no kernel edits + guard + fingerprints.
- **Honesty** = shipped vs sibling vs target vs open. No claim of cross-verification. `mxcore` evidence, not spec. `mxlang` not actors; `mxcore` not interpreter; no `mxwork`.

---

## 24. Glossary

### Adopted target vocabulary

- **`mxlang`**: pure standalone tag-driven runtime; depends only on `mxtree`.
- **kernel**: loop + `Activation` + scope + effect parking + fuel + faults.
- **tag**: concrete uppercase code name; not kernel string matching.
- **`OpSpec`**: authoring record for one tag.
- **`Registry`**: mutable authoring collection; `freeze()` -> frozen tables.
- **op table**: dense `List[OpEntry]` thin fn ptrs + flags.
- **`op_fingerprint`**: hash of op table.
- **`native_table`**: frozen pure native fn table.
- **`native_fingerprint`**: hash of native table.
- **`Unit`**: parsed program source + kind + binding + symbols + name.
- **`Program`**: `units`, `symbols`, tables, fingerprints, `default_entry?`.
- **`Document`**: data document only (`$in`,`$msg`,`$out`,scratch,DB row).
- **callable**: named `workflow`/`xrule`/provider kind; one family.
- **`Symbol`**: resolved name; global callable/local target/attr ref.
- **`Activation`**: `{op,node,cursor,s0,s1,s2,scope}` fixed ints.
- **`UnwindStack`**: kernel `List[UnwindState{kind,fault,value}]`.
- **`Directive`**: `{code,arg}`; `DONE`,`PUSH`,`STAY`,`YIELD`,`HALT`,`RAISE`,`PASS`.
- **`Effect`**: `{kind,payload,seq}`.
- **`EffectResult`**: `VALUE|TREE`, value, tree, parts.
- **`EffectPart`**: named result part.
- **`EffectSink`**: host `submit`+`poll`; not `mxlang`.
- **`Fault`**: `{code,subcode,message,detail,line,col,tag,node,step}`.
- **capability**: named permission; frozen bit; no kernel `CAP_*`.
- **native**: pure host fn; inline; fuel; I/O as effects.
- **`INVOKE_STATIC`**: standard generic effect call.
- **provider**: contributes `OpSpec`s + effect kinds; no kernel edit.
- **`mxactors`**: actor provider; `SEND`/`REPLY`/`EMIT`; not `mxlang`.
- **`mxpersist`**: seeded generic persistence contracts.
- **`mxdb-pg`**: PostgreSQL implementation.
- **`mxcore`**: assembly; not interpreter/persistence/SQL.
- **`mxtree`**: strict XMLform + typed JSON + `XML` + canonical only.
- **`mxdb-mongo`**: deferred.
- **no `mxwork`**.

### Current names

**`mxlang` (target kernel):** `Program`, `Machine`, `Effect`, `Activation`, `Directive`, `TagCtx`, `OpSpec`, `Registry`, `FrozenRegistry`, `Callable`, `Symbol`, `Unit`, `Workflow`, `XRule`, `ScopeTable`, `EffectResult`, `EffectPart`, `NativeCtx`, `InvokableTable`, `CapabilitySet`, `EffectHandler`, `InvokeHandler`, `CAP_*` (in `capability.mojo`). `SEND` is not in `mxlang`.

**`mxcore` (shipped MVP, not target):** `mxcore.core`, `mxcore.actors`, `Doc`, `Frame`, transitional `Control`, wide `Effect`, `Machine.edit`, `DocStore`, `DBStore`, `DurableStore`, `mxtree`, `mxpersist`, `mxdb-pg`, `mx-http`, `mxhost`, `mxrun`. These are evidence, not target.

### Rejected / removed names

`Module`, `Frame`, `Signal`, `Dialect`, `TagSpec`, program-side `Document`, `Compiled`, `main=`, `Task`, `Doc`, `rule_defs`, `DOC_RULES`, `graph_mode`, `check:Int`, `Registry.checks`, `OpSpec.stmt`+`expr`, `before/after` in target, `Machine.edit`, `Machine.before/after`, `exit`, kernel `CAP_*`, `Effect.into/scope/generation/effect_id`, `InvokableTable` runtime, machine `_push_*`/`_advance_*`/`_finish_*`, `control_kind`, `frame_rule`, `FR_*`, `FR_BLOCK`, `FR_WHILE`, `FR_FOR`, `FR_FOREACH`, `FR_CALL`, `FR_GRAPH`, `FR_TRY`, `FR_CATCH`, `FR_FINALLY`, `SIG_*`, `CTL_*`, `mxwork`, `requires=` in v1. `before/after` narrowly reintroducible per section 20. `mxdb-mongo` deferred. `mxstore`/`mxschema` not chosen.

---

## 25. Honest status

### Shipped & tested

`mxcore` MVP. `mxdb-pg`. `mx-http`. `mxpersist`. `mxtree`. `mxrun`. `mxhost`. Real PostgreSQL. Core `Effect`. `TRY/CATCH/FINALLY`. XRules. Graph. `SEND`. `INVOKE_STATIC`. DB. Actors. Services. Durable host. `mxcore` still bundles `mxcore.core`. Not `mxwork`. Not `mxdb-mongo`.

### Sibling repos

`mxlang` (target kernel, own suite green), `mxtree`, `mxpersist`, `mx-http`. `mxtree`/`mxpersist` are wired into `mxcore`/`mxdb-pg`; `mxlang` is not wired into `mxcore`. Not the full corpus. `mxlang` spikes run; not the baseline. Do not claim cross-verification.

### Target/not yet

Pure `mxlang`. `mxtree` only. 5-part kernel. 6-method tag contract. `Directive`. `Activation`. `UnwindStack`. `Unit`. `Program`. Callables. Entry. Frozen tables. Fingerprints. Slim `Effect`. `EffectSink`. Fixed faults + subcodes. Caps names->bits. Natives table. Provider. `mxactors`. `mxdb`. `mxdb-pg`. `mxcore` assembly. `mxdb-mongo`. `Machine.edit` removal. No `Machine.before/after`. No kernel `CAP_*`. No `mxwork`. **M1 not passed. M1.5 not passed. M2 not started.**

### Open

`FOREACH` mutation; native fuel; `Directive` payload; node packing; blob escape hatch; `link_check` set; `SEND` split; native pack; `mxdb` name; `mxactors` timing; remaining `mxpersist` store/durable boundary; durable DB journaling; worker offload; named-query timing; replacement count; `requires`; reserved names; review artifacts; `GO` commands; doc split reconsiderable.

---

## 26. One last picture

You don't need to memorize every detail. Keep the picture:

**Small pure kernel. Self-sufficient tags. Tiny slips. Tiny stack cards. Polite effects. Clear faults. Named permits. Locked tables. Safe restore. Oracle-first proof. Provider extension. Agent guardrails. Honest status.**

If you can remember that, you can read any part of the full `VISION.md`, `mxlang`, or `mxcore` and know where things belong.
