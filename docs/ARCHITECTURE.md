# Architecture — `mxlang` kernel, tags, providers (synced)

**Status:** non-normative companion. **The target kernel is now the engine;
not every VISION item is implemented yet.** The
single source of truth is **`mxcore/docs/VISION.md`** (v0.5.4). This page
summarizes the architecture **in sync with VISION**; it introduces no new
vocabulary and no new contracts. For the lay-person guide,
see `mxlang/docs/MXLANG_IN_NUTSHELL.md`. The pre-rewrite proposal (older
`Dialect`/`TagSpec`/`Module`/`Document`/`<task kind>` vocabulary) is preserved
verbatim in `mxlang/docs/ARCHITECTURE.history.md` for reference; it is **not**
normative.

---

## 1. The core reframe

Three independent concerns are kept separate:

| Axis | Today (seed, evidence) | Target (VISION v0.5) |
|---|---|---|
| **Syntax/schema** | `OpSpec` rows + string mini-grammar; `check:Int` | `OpSpec` (owns `validate`, declarative attrs/grammar, `symbol:<kind>`); `link_check`; **no `check:Int`/`Registry.checks`** |
| **Behavior** | function pointers returning transitional `Control`; `Machine.step` returns `Directive` | tags own `eval`/`exec`/`enter`/`resume`/`unwind`; return small **`Directive`** |
| **Orchestration** | `Program(workflow, rules)`, inferred `graph_mode`, privileged `<workflow>` root, `rule_defs`, `DOC_RULES` | **`Program` of `Unit`s**; no privileged root; **callable unification**; entry is an argument |

```text
mxtree        data: XMLform, typed JSON, XML, canonical XML
mxlang        pure kernel + standard tag set + Effect; depends only on mxtree
providers     OpSpecs + effect kinds added before freeze; no kernel edit
              (mxdb = DB provider; mxactors = actor provider; LLM = EffectSink)
mxcore        assembly: scheduler, service, host, router; NOT interpreter/persistence/SQL
```

Dependency direction is always downward. **The kernel never imports a provider,
`mxcore`, `mxdb*`, `mxactors`, `mxpersist`, or `mx_http`.** No hidden I/O. No
`mxlang.db`/`mxlang.std` package split in v1; no `mxwork`; `mxdb-mongo`
deferred.

**Most important decision:** the kernel knows only the contracts, **not names.**
It does not know `workflow`, `xrules`, `xrule`, `start`, `node`, `decision`,
`end`, `IF`, `SET`, `GET`, `CALL`, `TRY`, `GET_DOCUMENT`, `SEND`, or any
document-kind name.

---

## 2. Kernel = five things; tag = self-sufficient

### Kernel owns only

1. **execution loop**;
2. **activation stack** (`Activation`);
3. **scope/value table**;
4. **effect parking + resumption** (`Effect`);
5. **fuel + faults** (`Fault`).

No per-step string lookup. No boxed trait dispatch. No `Machine._push_*`/
`_advance_*`/`_finish_*`, no `control_kind`, no `frame_rule`. **`Machine.edit`
is removed.**

### Tag contract (`OpSpec`)

Every tag owns a fixed method set and is **self-validating**:

```text
validate(ctx, node)              // attrs, children, refs, static faults; no check:Int
eval(ctx, node) -> Value         // expressions, pure/hot
exec(ctx, node) -> Directive     // statements; opens no activation unless it yields
enter(ctx, act) -> Directive     // opens activation, or DONE
resume(ctx, act, kind, arg) -> Directive
unwind(ctx, act, kind, arg) -> Directive   // RETURN/BREAK/CONTINUE/fault; PASS falls through
```

Every method takes a mutable **`TagCtx`** first: eval/path callbacks plus
`scope`, `steps`, `fuel`, and `data`/`input`/`message` handles. Tags use it
instead of reaching into `Machine`.

A tag returns only **`Directive { code, arg }`**; it never mutates the stack.
There is **no `exit`**; `unwind` is the single non-local exit. **No
`Machine.before/after`.** (`OpSpec.before`/`after` already exists in current
code; it is removed in target and reintroducible only **narrowly** —
`-> None`, `before→exec→after`, own-scope, no effects, no `Directive`
override, no cross-tag ordering; see VISION §2.1.7.)

### `OpSpec` shape (target)

```text
OpSpec {
  tag, pos, attrs, grammar,
  validate, eval, exec, enter, resume, unwind,
  activation_slots, caps, effects,
  root, opaque_children, opens, needs
}
```

- Every method takes `mut TagCtx` first; v1 still passes explicit `Activation`/`node` until `Program.units` node resolution lands.
- `attrs` declared types: `path | name | int | expr | symbol:<kind> | bool | enum | literal`.
- `root` — may be a unit root (no hardcoded `<workflow>`-only check; no `is_node_tag`).
- `opaque_children` — loader doesn't walk into it.
- `opens` — pushes child activations.
- `needs` — declared load facts (read-only facts bag; no `CheckCtx` soup).
- `caps` — **named capabilities** (not kernel `CAP_*`).
- `effects` — effect kinds it may emit.
- **No `check:Int`, no `stmt`+`expr` split, no `before`/`after` in target, no `Dialect`, no `TagSpec`, no `HandlerRef`.**

### `Directive`

```text
DONE | PUSH(child) | STAY | YIELD(effect) | HALT | RAISE(kind) | PASS
```

- **Leaf rule:** `PUSH(leaf)` runs inline; temporary activation only if the leaf yields an effect.
- **Unwind:** pop top-to-bottom asking `unwind(kind)`; first non-`PASS` wins.
- **`FINALLY`:** `RETURN`/fault inside replaces in-flight; `DONE` preserves; still runs.
- **Fault attribution:** innermost `PUSH` node, not parent.

### `Activation` (replaces `Frame`)

```text
Activation { op, node, cursor, s0, s1, s2, scope }   // fixed-size integers
```

`Value`/`Fault` never in slots; `Value`/`Fault` in scope table or
**`UnwindStack = List[UnwindState{kind,fault,value}]`**. `op == bind(unit,
node)`. No `Frame`, no `FR_*`, no `FrameRule`, no `StepResult`, no byte arena,
no provider serialization. Flat-op lowering rejected for now. Provider needing
>3 slots uses a blob escape hatch, not a wider record.

---

## 3. Registry, freeze, dense op table, fingerprints

A **`Registry`** is the **authoring** collection of `OpSpec`s (and registered
unit kinds). It is mutable during registration and immutable after **`freeze()`**.
No `Dialect`; no `DialectBuilder`/`DialectSnapshot`; no `TagSpec`.

`freeze()`:

1. normalize/sort registration order (deterministic);
2. hard error on duplicate tag / unit kind / effect kind / capability;
3. assign dense **op ids**;
4. assign **capability bits sorted by name**;
5. build dense **`op_table`** (`List[OpEntry]` thin fn ptrs + flags);
6. build **`native_table`** (thin fn ptrs);
7. compute **`op_fingerprint`** + **`native_fingerprint`**;
8. make immutable; shared behind `ArcPointer`.

Runtime dispatch = dense index. `mxlang` ships a standard tag set; providers
merge in before freeze. Unknown tag = static error; no runtime fallback.
**No `requires=` in v1.** Flat uppercase tags + hard collision.

### Mojo constraints

Registration-time traits only; runtime dispatch is table of **thin function
pointers on a type alias**; concrete function types in fields; no captures;
named module-level `def`s; no runtime trait-object vtable over unknown types;
no `Machine[Registry]`. Trait-pack compile-time registration is authoring-only.
`XMLform` arena ids/borrowed access; no per-step handle copies.

---

## 4. `Unit`, `Program`, callables, symbols, entry

### `Unit` (not `Module`, not `Document`)

```text
Unit { tree, kind, binding /* node->op */, symbols, name?, content_hash? }
```

One parsed program source. **`Document` is reserved for data documents**
(`$in`,`$msg`,`$out`,scratch,DB row). Unit kind registered; standard kinds
`workflow`, `xrules`, `xrule`; providers may add. No privileged root. No
`Doc`. No `Module`. No `Image`. No `DocumentKind`.

### `Program` (not `Compiled`)

```text
Program {
  units, symbols,
  op_table, native_table,
  op_fingerprint, native_fingerprint,
  default_entry?
}
```

Linked image. **`Registry` is not a field.** No `main=`. No `Compiled`. No
`Task`. No `rule_defs`. No `DOC_RULES`. No `graph_mode`. No privileged `rules`
second document.

**Implementation.** `mxlang::Program` (`mxlang/program.mojo`) is this linked
image: `units`, `symbols`, `entry_unit`/`entry_node`, `frozen`. `mxlang::Machine`
(`mxlang/activation_loop.mojo`) consumes it. The legacy `Program`/`Machine`
engine has been removed.

### Callable unification

`workflow`, `xrules`, `xrule`, provider kinds = **one callable family**.
`workflow` = callable whose body is a statement sequence; `xrules` = unit kind
exporting named `xrule` callables. `CALL` callable invocation unified.
Bare `xrules` library runs if entry points at a callable. **No `Task` type.**

### Symbols

Callables global. `next to=` local to enclosing callable incl. nested blocks.
Duplicate global = hard error. Local/global collision = hard error; no
shadowing. `symbol:<kind>` attribute references resolved at load.

### Entry

Entry is an **argument** (`Machine(entry=...)`, `mxrun --entry`). Default:
unique callable → unique workflow → error. **No `main=`.** Graph `entry=`
(inside a callable) is graph start, separate.

---

## 5. Loading pipeline (no central special cases)

1. **parse**;
2. **resolve references** (callables, local `next`, `symbol:<kind>`, graph
   targets, unit kinds, globals);
3. **per-construct `validate`** (generic declaration-driven walker drives;
   tag owns check);
4. **`link_check`** (arity, param-name equality, target exists, collisions);
5. **bind** node→op; callable→global symbol;
6. **select entry**.

No `validate_program`-only-workflow; no `validate_rules`-only-xrules; no
`is_node_tag`; no walker special-cases (`LITERAL`,`WHILE`,`FOR`,`FOREACH`); no
`Registry.checks`; no `check:Int`; no `before`/`after` load ordering. A
**generic walker is fine; central special cases are not.** `Workflow`, `XRules`,
`XRule` validate themselves; kernel doesn't know them.

---

## 6. Effects, natives, faults, capabilities

### Effects

No hidden I/O. A tag emits **`Effect { kind, payload, seq }`**, parks
(`STATUS_EFFECT`), host resolves, `machine.resume(EffectResult)` /
`resume_fault`. `kind` dense id; `payload` request tree. **Slim:** no
`into`/`scope`/`generation`/`effect_id`. Issuing tag's `resume` places result;
kernel graft/write helpers. `EffectResult`/`EffectPart` are carriers. No
callbacks; no trait objects. **`EffectSink` (host/actors) `submit`+`poll`;**
not `mxlang`. `mxlang` imports no `DocStore`. 

- DB provider tags `GET_DOCUMENT`/`PUT_DOCUMENT`/`SCAN`/`REFERRERS`/`TXN` emit
  `<db>`; **`mxdb`, not `mxlang.db`.** Provider proof: no context handle;
  `GET_DOCUMENT` never touches `DocStore`.
- `SEND`/`REPLY`/`EMIT` = **`mxactors` provider**; `mxlang` standard tags don't
  know actors.
- `INVOKE_STATIC` standard generic effect call. `mxlang` performs no I/O.

### Natives

Pure host fns (`Json.parse`,`Xml.get`,...). Frozen runtime table of thin fn
ptrs; own `native_fingerprint`. Pure inline + fuel by input size; I/O/
nondeterministic natives are **effects**. `InvokableTable` host-side only.

### Faults

`Fault{code,subcode,message,detail,line,col,tag,node,step}`. **Fixed base
codes** `type,arith,path,native,user,static,budget,limit,state,denied,rule,
depth`. Catchability = base-code property. `TRY/CATCH` + `CATCH code=` +
**`CATCH subcode=`**; `FINALLY`. **Extensions own subcodes, not base codes.**
No fault-kind registry. No silent failure. `budget`/`limit`/`state`/`denied`/
`rule`/`depth`/`static` non-catchable.

### Capabilities

**Named** permissions; declared; frozen to **bits sorted by name**; kernel
checks an allow-mask; `caps_mask` name reconsiderable. **No kernel `CAP_*`.**
`NativeCtx`. `allow-*` manifest names. No hidden I/O. No provider-context
mechanism; no `AnyProvider`.

---

## 7. Fuel, snapshots, purity

**Fuel** = observable behavior: one unit per statement, per loop iteration, per
call entry. `Machine.run(fuel)` sets budget; `SUSPENDED + budget`; resumable.
Budget tests assert suspend-and-resume equivalence. `mxrun`/`mxcore` add
limits. No unmeasured perf claims; measured baseline. 

**Snapshots.** Store **unit content hash + node ids**, not op ids/bit positions/
hook identity. Restore re-binds; **fails closed**; `op==bind(unit,node)`;
`op_fingerprint`+`native_fingerprint`. `UnwindStack` codec. No `Machine.edit`;
new `Program` generation at activation boundary. **Pure kernel; no hidden I/O;
no hidden global state.**

---

## 8. Provider model

A **provider** returns `OpSpec`s + effect kinds, merges before freeze; **no
kernel change**, no `Machine` edit, no grammar edit, no `check:Int`, no
context handle. `validate` gets load facts via facts bag; runtime via effects.
Hard duplicate error. No runtime plugin discovery. No `Dialect`. No `TagSpec`.
`mxactors` is a provider; `mxlang` not actors. `mxdb` DB provider; `mxdb-pg`
implementation; `mxpersist` contracts; `mxcore` assembly. `mxdb-mongo`
deferred. No `mxwork`. No cycles; nothing depends on `mxcore`.

**Workflow, XRule, and XmlTags are providers.** `Workflow` registers
`workflow`/`task`/`next` and owns the task table, entry, and jump unwind;
`XRule` registers `xrule` and owns parameter checks and symbol collection;
`XmlTags` registers `XML`, a pipeline over `mxtree.XML` view operations.
`target_registry()` stays the pure core; `embedding_registry()` composes core +
`Workflow` + `XRule` + `XmlTags`. No node taxonomy
(`start`/`node`/`decision`/`end`) is required.

---

## 9. Term map: pre-rewrite → v0.5

| Old (`ARCHITECTURE.history.md`) | v0.5 (`mxcore/docs/VISION.md`) |
|---|---|
| `Dialect`, `DialectBuilder`, `DialectSnapshot`, `StdDialect` | `Registry` + `OpSpec` + frozen `op_table` + `native_table` + fingerprints |
| `TagSpec` | `OpSpec` |
| `Module`, `Image` | `Unit` (program source); `Program` (linked image); **no `Module`** |
| `Document` (program source), `DocumentKind` | `Unit` + registered `kind`; `Document`=data only; **no `DocumentKind`** |
| `mxlang.kernel`/`mxlang.std`/`mxlang.db` | `mxlang` pure; `mxdb`/`mxactors` providers; `mxcore` assembly; no `mxlang.db` |
| `task kind="..."`, generic `<task>`, `Task` | callable unification; `workflow`/`xrule`/provider kinds; **no `Task`** |
| `Signal` (wide) / `StepResult` | `Directive {code,arg}`; **no `Signal`** |
| `Frame`, `FrameRule`, `add_frame`, `FR_*`, `StepResult` | `Activation` (7 ints); `UnwindStack`; no `FrameRule` |
| `FrameHandler` | `enter`/`resume`/`unwind` |
| `check:Int`, `Registry.checks`, `CheckCtx` | `OpSpec.validate`; `link_check`; facts bag |
| `Handler`, `HandlerRef`, `StmtHandler`, `ExprHandler`, `CheckFn`, `Hook` | `validate`/`eval`/`exec`/`enter`/`resume`/`unwind`; `->Directive` |
| `Effect {request,into,scope,generation,effect_id,effect_seq}` | `Effect{kind,payload,seq}` |
| `CAP_*` kernel constants | named caps → bits; no kernel `CAP_*` |
| `requires="std/1 db/1"` | skipped v1; hard collision |
| `Machine.edit` | removed; executions pin one immutable program; fail-closed restore |
| `main=` | entry argument + default policy |
| `Compiled` | `Program` |
| `DOC_RULES`, `rule_defs`, `graph_mode` | callable unification / per-`Unit` |
| `mxlang/db` extension example | `mxdb` provider |
| `mxlang` std dialect | `mxlang` standard tag registry + `Registry` merge |
| `mxstore`/`mxschema`/`mxdb-mongo` current | not chosen; `mxdb-mongo` deferred |

### Not adopted (do not reintroduce)

`Module`,`Frame`,`Signal`,`StepResult`,`Dialect`,`TagSpec`,`Document`(program),
`DocumentKind`,`Compiled`,`main=`,`Task`,`Doc`,`Image`,`rule_defs`,`DOC_RULES`,
`graph_mode`,`check:Int`,`Registry.checks`,`OpSpec.stmt`+`expr`,`before/after`
in target,`Machine.edit`,`Machine.before/after`,`exit`,`FrameRule`,`FR_*`,
`SIG_*`,`CTL_*`,`_push_*`,`_advance_*`,`_finish_*`,`control_kind`,
`frame_rule`,kernel `CAP_*`,`Effect.into/scope/generation/effect_id`,
`InvokableTable` runtime,`mxlang.db`,`mxlang.std`,`mxlang.kernel`,
`requires=`(v1),`mxwork`,`mxdb-mongo`,`mxstore`,`mxschema`. `mxcore` not
interpreter/persistence/SQL. `mxlang` not actors. `mxdb-mongo` deferred.

---

## 10. Honest status

- **One engine today.** The target `Program`+`Machine` kernel. The legacy
  `Program`/`Machine`/`Doc`/`Frame`/`Control` engine, graph mode, `SEND`, and
  the rules document are removed. `mxlang` has no DB tags and no DB tests; DB
  is a provider extension (`GET_DOCUMENT` etc. yield `<db>` effects).
  Still missing from the target: capability names→bits, `EffectResult` named
  parts on resume, and full `OpSpec.validate` coverage. Snapshot round-trip is
  landed (`mxlang/snapshot.mojo`, `tests/test_snapshot.mojo`).
- **`mxlang`** kernel cut over. Capability names are assigned dense bits at
  registry freeze (`capability.mojo`, `registry.mojo`); native invokables carry
  capability name lists (`invokables.mojo`).
  Not cross-verified against `mxcore`; M1.5 not signed off for the current
  heads; M2 not started.
  Not cross-verified against `mxcore`; M1.5 not signed off; M2 not started.
- **`mxcore`** shipped MVP bundling `mxcore.core`; still pins `mojobox`; not
  importing `mxlang`. `mxcore` evidence, not spec.
- **`mxactors`,`mxdb`,`mxpersist`** not built/split yet. `mxdb-pg`,`mx-http`
  shipped. `mxdb-mongo` deferred. No `mxwork`.
- **`mxlang/spikes/`** (`spike_kernel`,`spike_registry`,`spike_frame_cost`)
  run; **Track-B proof, not normative semantics**; not the M1.5 baseline.
- **This doc** is non-normative; **VISION §0.2/§2/§8.1/§12/§13** authoritative.

---

## 11. Relationship to other docs

- **`mxcore/docs/VISION.md`** — normative single source (kernel, tag contract,
  `Unit`/`Program`, `before`/`after` §2.1.7, guardrails §8.1, glossary §12,
  open questions §13, migration §9). 
- **`mxlang/docs/MXLANG_IN_NUTSHELL.md`** — lay-person guide; no reviewer refs.
- **`mxlang/docs/ARCHITECTURE.history.md`** — pre-rewrite proposal; historical;
  not normative; older vocabulary.
- **`mxlang/docs/LANGUAGE.md`**, **`mxlang/docs/RUNTIME_INTERNALS.md`** —
  shipped-seed reference; inherited; may mention removed layers; **not target**.
- **`mxlang/AGENTS.md`**, **`mxcore/AGENTS.md`** — engineering rules +
  agent guardrails.
