# `mxlang` implementation design

> **Non-normative implementation companion.**
> Normative single source of truth: `mxcore/docs/VISION.md` (**v0.5.4**).
> This document says **how to build what VISION says**, with concrete Mojo-oriented shapes, invariants, loader/machine rules, tests, and migration order.
> It introduces **no new vocabulary**, no new contracts, and **no claim that current `mxlang` code already implements the target**.
> Append-only discussion history: `mxlang/docs/DESIGN_LOG.md`.
> Lay-person guide: `mxlang/docs/MXLANG_IN_NUTSHELL.md`.
> Synced architecture companion: `mxlang/docs/ARCHITECTURE.md`.
> Pre-rewrite architecture proposal: `mxlang/docs/ARCHITECTURE.history.md`.
> Shipped-seed references: `mxlang/docs/LANGUAGE.md`, `mxlang/docs/RUNTIME_INTERNALS.md`; inherited, possibly stale, **not target**.

---

## 1. Scope and honesty

### What `mxlang` is

A **small, standalone, pure, tag-driven program runtime**:

- input `Program`;
- output result or `Fault`;
- **`mxtree` only**;
- no hidden I/O;
- no database, actor, service, persistence, HTTP, LLM, or `mxcore` inside `mxlang`;
- no `mxwork`; no `mxdb-mongo`.

`mxlang` is **not actors**. `mxlang` is **not persistence**. `mxlang` is **not SQL**. `mxlang` is **not service assembly**. Providers and hosts do those outside.

### Status vocabulary

- **Current `mxlang`:** target kernel cut over; evidence, not contract.
- **Current `mxcore` MVP:** shipped `mxcore`; evidence, not specification.
- **Target:** `mxcore/docs/VISION.md` v0.5.4.
- **Design draft:** this file.
- **Not verified:** target shape not yet proven by a recorded performance baseline or provider proof; the suite, guard, and snapshot round-trip are green, and the conformance corpus is not yet cross-verified against `mxcore`.

### Current `mxlang` is the target kernel (cut over)

`mxlang` now runs the target loop: `Program` (units, symbols, entry, frozen op/
native tables) and `Machine` (Activations, directives, scopes, effect parking,
fuel, faults). `Effect{kind,payload,seq}` is slim. `Workflow` and `XRule` are
provider tag sets; `embedding_registry()` composes them. `SEND` and graph mode
are removed (`mxactors` owns `SEND`).

Not yet landed (do not claim them): capability names→bits (`CAP_*` integers
remain in the native provider layer), `EffectResult` named parts on resume,
full `OpSpec.validate` coverage, host `EffectSink` integration, the default
entry policy (unique callable→workflow), and full M1.5 conformance against
`mxcore`. Snapshot round-trip is landed (`mxlang/snapshot.mojo`,
`tests/test_snapshot.mojo`).

Names in VISION §12.2 are landed only where code and tests show them. Verify
exact Mojo syntax in code before editing.

### No invented scaffolding

Reject my own simplifications unless later adopted explicitly:

- `ValidateFn` — **invented**; use **`validate`** (landed).
- `kind_flags` — **invented**.
- `NativeEntry` — **invented**.
- `OpEntry`-collapse — my pseudo merged `OpSpec` + frozen table. `OpEntry` name appears in VISION, but **exact layout is not verbatim**.
- `DONE=0`, `PUSH=1`, ... — pseudo, not normative encoding.
- `Fault` inside `UnwindState` — exact representation TBD.
- `Symbol` + `Callable` duplication — possible simplification, not current proof.
- `mxlang.db`, `mxlang.std`, `mxlang.kernel` — **not** target packages.
- `mxdb-mongo`, `mxwork`, `mxstore`, `mxschema` — not target.

---

## 2. Guiding principle: ownership, not just no `check:Int`

**Verbatim intent:**

> The component that owns a piece of behaviour should also own the decisions about that behaviour. The scheduler or executor should coordinate, not take over that responsibility. The executor shouldn't know how an IF validates its children, how a CALL checks its arguments, or how a RETURN behaves. It should dispatch to the appropriate implementation and act on the Directive it receives. If a particular lifecycle operation doesn't apply to a tag, that tag should simply do nothing for that operation. We shouldn't invent central logic to compensate.

`mxcore/docs/VISION.md` states the corresponding contract: tags own **`validate`**, **`enter`**, **`resume`**, **`unwind`**, **`exec`**, and **`eval`**; the kernel applies the returned **`Directive`**.

### Consequences

1. **`Machine`, `Scheduler`, `Executor`, `Registry`, `Dialect`, `grammar.mojo`, `checks.mojo`, `control_kind`, `frame_rule` do not know tag-specific behavior.**
2. **No `if tag == "IF"`, `if tag == "CALL"`, `if tag == "RETURN"`, `if tag == "LITERAL"`, hardcoded `<workflow>`, `is_node_tag`, `DOC_RULES`, `FR_*`, `SIG_*`, `CTL_*`.**
3. **No per-step string lookup; no boxed trait-object dispatch.** Dispatch = dense table index; registration-time traits only.
4. **No central re-implementation.** `match` on `Directive.code`, not on tag name.
5. **Noop pass-through.** If an operation doesn't apply, noop. No artificial central logic.
6. **Ownership ≠ no contract.** Uniform **`OpSpec`**, **`Directive`**, **`Activation`**, **`Effect`**, **`Fault`**, **`Unit`**, **`Program`**, facts bag, frozen tables, fingerprints, scope, limits are still needed.
7. **`mxlang` pure.** `mxactors`, `mxdb`, `mxdb-pg`, `mxpersist`, `mxcore`, `mx-http` are providers/hosts outside.
8. **`mxactors` is a provider; `mxlang` is not actors.** `mxdb` is a provider; `mxlang` has no `mxlang.db`.

---

## 3. Kernel: exactly five responsibilities

The kernel owns only:

1. **execution loop**;
2. **activation stack** (`Activation`);
3. **scope/value table**;
4. **effect parking + resumption** (`Effect`);
5. **fuel + faults** (`Fault`).

Everything else is a **tag** or **provider**.

**Not kernel:** `IF`, `SET`, `GET`, `CALL`, `TRY`, `RETURN`, `BREAK`, `CONTINUE`, `FINALLY`, `workflow`, `xrules`, `xrule`, `GET_DOCUMENT`, `SEND`, unit kinds, DB, actors, persistence, HTTP, LLM, `mxcore`, `mxdb-pg`, `mxpersist`, `mx-http`.

### Kernel invariants

1. `op == bind(unit, node)`.
2. No `Value` or `Fault` in `s0..s2`.
3. `Value` / `Fault` in scope table or `UnwindStack`.
4. Fixed-size `Activation`; no provider serialization tax.
5. No `Machine.edit`; no `Machine.before/after`; no `check:Int`; no `exit`.
6. No `Machine._push_*`, `_advance_*`, `_finish_*`, `control_kind`, `frame_rule`.
7. No hidden I/O; no hidden global state.
8. `op_fingerprint` + `native_fingerprint` checked at construction and restore.
9. Snapshots store **unit content hash + node id**, not op ids, bit positions, hook identity.
10. Restore rebinds; **fails closed**.
11. No provider-context mechanism; no `AnyProvider`; effects + read-only facts only.
12. No runtime plugin discovery; no `Dialect`; no `TagSpec`.
13. `mxlang` contains no actor/DB/persistence symbols.
14. No `mxdb-mongo`; no `mxwork`.

---

## 4. Tag contract: six lifecycle responsibilities; noop vs absent

### Six responsibilities are real; six separate pointers are a mechanical choice

A tag may need all; others need one or two. **Executor doesn't care.** It only dispatches and applies `Directive`.

```text
validate(ctx, node) -> None                 // load-time self-check
eval(ctx, node) -> Value                    // expression, pure/hot
exec(ctx, node) -> Directive                // statement, inline
enter(ctx, act) -> Directive                // open activation
resume(ctx, act, kind, arg) -> Directive    // child/effect finished
unwind(ctx, act, kind, arg) -> Directive    // RETURN/BREAK/CONTINUE/fault
```

`ctx` is a mutable `TagCtx` (eval/path callbacks, scope, steps, fuel,
data/input/message). v1 passes explicit `Activation`/`node` as scaffolding
until `Program.units` node resolution lands.

**`validate` separate.** Load phase.
**`eval` separate.** Pure expression returning `Value`; not `Directive`; inline leaf.
**`exec` separate.** Statement returning `Directive`.
**`enter` / `resume` / `unwind` separate.** Lifecycle.
**No `exit`.** `unwind` is single non-local exit.
**No `before`/`after`.** Target dropped; narrow-only reintroduction per `mxcore/docs/VISION.md` §2.1.7. No `Machine.before/after`. No cross-tag ordering.
**`link_check` optional tag-owned after references.** Not a runtime seventh method; could be called `validate` after refs. Not central tag knowledge.

### Possible reductions (not adopted)

- combine `enter` + `resume` + `unwind` into `step(phase,...)`; tag matches phase; executor simpler; but per-call matching returns.
- single `call(phase,...)`.
- combine `exec` with `enter` + `resume`. But **leaf rule** + inline `exec`.
- separate `eval`.

**Not reducing without Track B + conformance proof.** Six responsibilities don’t force six pointers.

### `Directive`

```text
Directive { code, arg }
DONE | PUSH(child) | STAY | YIELD(effect) | HALT | RAISE(kind) | PASS
```

- `DONE` — activation/statement finished.
- `PUSH(child)` — run child; resume me.
- `STAY` — keep activation; step again.
- `YIELD(effect)` — park; resume issuing tag with result.
- `HALT` — stop program; optional value/`arg`, exact payload representation open.
- `RAISE(kind)` — begin unwind; `kind` + `arg`.
- `PASS` — `unwind` not handled; keep unwinding.
- Tag never mutates stack. Kernel applies.
- `PASS` vs `RAISE(kind)` re-emit possible simplification; not adopted.

### Leaf rule

`PUSH(leaf)` runs leaf inline. No activation pushed for leaf that completes inline. Transient activation only if leaf **yields effect**, because `resume` needs owner.

### Unwind + `FINALLY`

`RETURN`, `BREAK`, `CONTINUE`, faults are **unwind kinds**. Pop top-to-bottom asking `unwind(kind)`. First non-`PASS` wins.

- Normal `DONE` inside `FINALLY` preserves in-flight; keeps unwinding.
- `RETURN` inside `FINALLY` replaces in-flight.
- Fault inside `FINALLY` replaces in-flight.
- `FINALLY` still runs.
- `CATCH code=` + `CATCH subcode=`.
- Fault attribution: innermost `PUSH` node.

---

## 5. Noop vs absent operation — don’t invent artificial work

Two valid approaches. **Not decided until measured.**

### Option A: common noop (lean initially if dispatch stays simple/predictable)

Stable table shape; no branch; uniform thin fn ptr; simpler executor.

```text
validate = noop_success
exec     = noop_DONE
enter    = noop_DONE
resume   = noop_DONE
unwind   = noop_PASS
eval     = not called for non-expressions; never noop-fake-Value
```

### Option B: absent operation; dispatcher skips it

Smaller table; optional type; branch at dispatch; fewer calls.

**Do not** require noop `eval` returning fake `Value`. **Do not** require noop `exec` on expressions. **Do not** require `enter` on leaves. **Do not** invent central logic to compensate. **Do not** return wrong noop (`unwind` noop must be `PASS`, not `DONE`; `exec` noop `DONE`; `enter` noop `DONE`; `resume` noop `DONE`; `validate` noop success).

### Measure

Track B benchmark + conformance: stable table + no branch vs smaller table + branch. **No intuition-only decision.**

---

## 6. `OpSpec` authoring vs frozen `op_table`

### Authoring `OpSpec` (VISION target; Mojo pseudo)

```text
OpSpec {
  tag,
  pos,
  attrs,                 // declared types: path|name|int|expr|symbol:<kind>|bool|enum|literal
  grammar,               // child grammar
  validate,
  eval,
  exec,
  enter,
  resume,
  unwind,
  activation_slots,
  caps,                  // named capabilities
  effects,               // effect kinds it may emit
  root,
  opaque_children,
  opens,
  needs                  // declared load facts
}
```

**`validate` field in VISION target.** It replaces `check:Int`. But **`ValidateFn` name is invented.** Current seed has `CheckFn`. Use `validate`. `validate` owned by tag; not external code. Noop allowed.

### Frozen op table

```text
Registry.freeze() ->
  op_table + native_table + op_fingerprint + native_fingerprint
```

`op_table` dense; thin fn ptrs + flags. `OpEntry` name in VISION; **exact Mojo layout TBD**.

**Don’t collapse `OpSpec` + `OpEntry` in design without proof.** `Registry` authoring; `op_table` hot path. `Registry` not a field of `Program`.

### Current seed is different

Current `OpSpec`: `tag,pos,attrs,grammar,op,check,stmt,expr,before,after`.
Current `Binding`: `doc,stmt_ops,expr_ops,node_keys`.
Current `check:Int` + `Registry.checks`.
Current `stmt` + `expr`.
Current `before`/`after`.
**Current ≠ target.**

---

## 7. Field review under ownership (three groups + candidates)

For every field ask:

- **Tag itself?** keep with tag.
- **Loader only?** keep only in loading/validation.
- **Scheduler/executor?** retain only if truly needed to coordinate.
- **Nobody?** remove.

**Not start by deleting. Proposed architecture; not verified redundancies.**

### Group 1: fields carrying someone else’s responsibility? (reconsider)

| Field | Assessment |
|---|---|
| `pos` | Questionable. If tag validates where it can appear, does loader need position rules? But current seed uses `pos` to split `stmt_ops` vs `expr_ops`. Under target, `eval` vs `exec` + `root` + `kind` + `validate` may suffice. **Not proven.** |
| `activation_slots` | Potentially redundant. Fixed `s0..s2`; tag owns integer state; kernel needn’t prescribe count. **Reconsiderable.** |
| `caps_mask` | Needs clarification. Kernel must enforce permissions; `caps` declaration vs frozen bit representation. **Separate security review.** |
| `effects_mask` | Needs clarification. Tag decides emissions; `YIELD` carries kind. Separate mask may be redundant. **My `effects_mask` invented; VISION says `effects`.** |
| `opaque_children` | Questionable. If no central recursive walker; tag validates own children. Current hardcodes `LITERAL`; replacement candidate. **Not proven.** |
| `opens` | Potentially redundant. `enter` returns `PUSH` vs `DONE`. Duplicated flag. **Not proven.** |

**Common theme:** is field needed by kernel to coordinate, or instruction telling kernel how to treat individual tag? **Performance can retain; must be demonstrated.**

### Group 2: dispatch mechanisms, not necessarily redundant

| Field | Assessment |
|---|---|
| `validate` | dispatch entry for tag-owned validation |
| `eval` | dispatch entry for tag-owned expression eval |
| `exec` | dispatch entry for tag-owned statement execution |
| `enter` | dispatch entry for tag-owned activation setup |
| `resume` | dispatch entry for tag-owned resume |
| `unwind` | dispatch entry for tag-owned unwinding |

**Not removing simply because tags own behavior.** Function pointers let scheduler/executor call appropriate implementation without knowing what tag does. **Optional noop/absent.** Separate six vs one `call(phase...)` is open; not proven.

### Group 3: program structure (less suspicious)

| Field | Assessment |
|---|---|
| `Unit.tree` | necessary source structure |
| `Unit.binding` | useful; maps nodes to op ids; current splits stmt/expr + `node_keys` |
| `Unit.symbols` | likely necessary exported definitions |
| `Unit.name` | useful diagnostics + entry selection |
| `Unit.content_hash` | useful snapshot identity; current uses `node_keys` + restore; not current `Unit` |
| `Program.units` | necessary linked sources |
| `Program.symbols` | necessary global callables |
| `Program.op_table` | necessary dispatch |
| `Program.native_table` | necessary pure native dispatch |
| `op_fingerprint` | useful compatibility check |
| `native_fingerprint` | useful compatibility check |
| `default_entry` | useful; entry can also be external argument |

### `Unit.kind` vs `Unit.binding[root]` — investigate

My draft says `Unit.kind` = dense op id of root tag; `binding` maps node id -> op id. **If `binding` includes root, `kind == binding[root_id]`. Candidate duplicate. Investigate before keeping both.**

But **not proven duplicate in current seed**:

Current `mxlang/mxlang/binding.mojo`:
```text
Binding { doc, stmt_ops, expr_ops, node_keys }
```
- binds only `POS_STMT`, `POS_EXPR`;
- **root `<workflow>` is `POS_DECL`, not bound**;
- `node_keys` snapshot identity;
- `Unit`/`Unit.kind` proposed target, not current `mxlang`;
- current `mxcore/docs/VISION.md` target says `Unit.kind`, but current code isn’t there.

Possible layouts:
1. `kind` separate; `binding` executable-only. Not duplicate.
2. `kind == op(root)`; `binding` every node incl root. Duplicate.
3. `kind` = registered unit kind; `binding` every node; root op derivable. Reconsiderable.
4. derive `kind`; keep `root_id`.

**Keep one source of truth.** Don’t remove `kind` without checking `root`, unit-kind registration, symbol registration, default entry, `workflow`/`xrules`/`xrule`, provider kinds, `Unit.kind`, `Unit` `kind`.

### Five candidates + `caps_mask` + `Unit.kind`

Start design review with:

1. `pos`
2. `activation_slots`
3. `opens`
4. `opaque_children`
5. `effects_mask` (or VISION `effects`)
6. **`Unit.kind` duplication**
7. **`caps_mask` separately because security enforcement is involved.**

`caps_mask` not redundant merely because tag owns `caps`. Kernel must enforce. But `caps` tag-owned + frozen check + no kernel `CAP_*`.

---

## 8. `Activation` and `UnwindStack`

```text
Activation {
  op,      // cached dense op; must equal bind(unit,node)
  node,    // unit-qualified node id
  cursor,  // child index
  s0, s1, s2, // integer tag state only
  scope    // handle into scope table
}
```

Fixed size. No strings. No `Value`. No `Fault`. No `Signal`. No `Frame`. No `FrameRule`. No `FR_*`. No provider serialization. `op` cache reconstructible but useful + restore check; not automatically redundant. `cursor` + `s0..s2` tag-owned but stored by kernel. **`activation_slots` on `OpSpec` separate redundancy**, not activation itself.

`activation_slots` reconsiderable; if removed, fixed s0..s2 + blob escape. Provider needing >3 integer slots uses **blob escape hatch** keyed by activation, not wider kernel record. Exact trigger open.

```text
UnwindStack = List[UnwindState{ kind, fault, value }]
```

Kernel-owned in-flight `RETURN`/`BREAK`/`CONTINUE`/fault. One codec; snapshot-able. Not tag-specific. Could it shrink to single pending `UnwindState` + `Directive`? **Not safely called redundant without `FINALLY` proof.**

---

## 9. `Unit`, `Program`, `Symbol`, `Callable`, `Registry`, `freeze`

### `Unit`

```text
Unit {
  tree, content_hash?, name?, kind, binding, symbols
}
```

One parsed program source. `Document` reserved for **data documents**. Not `Module`. Not `Image`. Not `Document`. Not `DocumentKind`.

**`kind` nuance:** VISION target says `kind` = dense op id of root tag. Current seed doesn’t have `Unit.kind`. Duplicate if `binding` includes root. Keep one.

### `Program`

```text
Program {
  units,
  symbols,             // global callables
  op_table,
  native_table,
  op_fingerprint,
  native_fingerprint,
  default_entry?
}
```

Not `Compiled`. Not `Module`. No `main=`. No privileged `<workflow>`. No `DOC_RULES`. No `rule_defs`. No `graph_mode`. No `rules`. `Registry` not field.

### Callable unification

`workflow`, `xrules`, `xrule`, provider kinds = one callable family. `workflow` callable; `xrules` unit kind exporting `xrule`s. Bare `xrules` can run if entry points at callable. **No `Task`.**

### Symbol vs Callable

`Callable` = named callable. `Symbol` = resolved name. Could merge `Symbol{name,kind}`. VISION has both; reconsiderable; not proven. Global callables; local `next`; `symbol:<kind>`; duplicate global hard error; local/global collision hard error; no shadowing.

### Registry + freeze

`Registry` mutable while providers register; **`freeze()`** then immutable.

`freeze()`:
1. sort/normalize;
2. hard duplicate error tag/unit kind/effect kind/capability;
3. dense op ids;
4. capability bits sorted by name;
5. `op_table`;
6. `native_table`;
7. `op_fingerprint`;
8. `native_fingerprint`.

No `Dialect`. No `TagSpec`. No `DialectSnapshot`. No runtime discovery. No `requires=` v1. Flat uppercase tags + hard collision.

### Mojo constraints

Registration-time traits only; runtime dispatch thin fn ptrs on type alias; concrete function types; no captures; named module-level `def`s; no runtime trait-object vtable; no `Machine[Registry]`. `XMLform` arena; no per-step handle copies.

---

## 10. Loader pipeline: no central special cases

1. **parse**;
2. **resolve references** (`symbol:<kind>`, `next`, graph `entry=`, unit kinds, globals, `CALL`, `INVOKE_STATIC`, DB symbol kinds if provider);
3. **per-construct `validate`**;
4. **`link_check`** (arity, param-name equality, target exists, collisions);
5. **bind** node->op; callable->global symbol;
6. **select entry**.

**No `validate_program`-only-workflow.** **No `validate_rules`-only-xrules.** **No `is_node_tag`.** **No `Registry.checks`.** **No `check:Int`.** **No `LITERAL`/`WHILE`/`FOR`/`FOREACH` special cases.** **No `before/after` load ordering.**

**Generic walker allowed; central special cases not.**

`pos`,`attrs`,`grammar`,`opaque_children`,`opens`,`needs`,`root` are reconsiderable under strict self-validation; not silently dropped. `link_check` tag-owned; not central knowledge.

---

## 11. Machine loop

Target step order:

1. peek current `Activation`;
2. if starting, `enter`;
3. if child/effect finished, `resume(kind,arg)`;
4. apply `Directive`;
5. charge fuel; check limits;
6. on `RAISE`, run **unwind**;
7. uncaught `Fault` return.

- `PUSH` push child; **leaf rule inline**.
- `DONE` pop + `resume` parent.
- `STAY` resume self.
- `YIELD` park `STATUS_EFFECT`; `machine.resume(EffectResult)` / `resume_fault`.
- `HALT` stop.
- `RAISE` unwind.
- `PASS` propagate.
- No `Machine.edit`.
- `Machine.run(fuel)` **resets fuel each call**; `SUSPENDED + budget`; resumable.

---

## 12. Effects, faults, capabilities, natives, `EffectSink`

### `Effect`

```text
Effect { kind, payload, seq }
```

Slim. `kind` dense id. `payload` request tree. `seq` order. **No `into`,`scope`,`generation`,`effect_id`.** Issuing tag `resume` places result. Kernel graft/write helpers. No hidden I/O. `STATUS_EFFECT`. `EffectResult`/`EffectPart` carriers. No callbacks; no trait objects.

DB provider tags emit `<db>`. `mxactors` provider `SEND`/`REPLY`/`EMIT`. `INVOKE_STATIC` standard generic effect call. `mxlang` performs no I/O.

### `EffectSink`

Host/actors `submit`+`poll`. Not `mxlang`. Folds actor/message/db/native/LLM effect executors. `mxactors` scheduler coordinates; doesn’t reimplement tags. `mxdb`/`mxdb-pg` executes `<db>`. `mxcore` assembly. No long if/else.

### `Fault`

```text
Fault{code,subcode,message,detail,line,col,tag,node,step}
```

Fixed bases: `type`, `arith`, `path`, `native`, `user`, `static`, `budget`, `limit`, `state`, `denied`, `rule`, `depth`. Catchability base-code. `CATCH code=` + `CATCH subcode=`. `FINALLY`. Extensions own **subcodes**, not base codes. No fault-kind registry. No silent failure.

### Capability

Named; declared; frozen sorted bit; allow-mask. `caps` tag-owned + frozen allow-mask check; `caps_mask` name reconsiderable, **not** kernel `CAP_*`. `NativeCtx`. No provider context. `allow-*`. No hidden I/O.

### Native

Pure host fn. `native_table`; `native_fingerprint`; inline; fuel by input size; I/O/nondeterministic natives = effects. `INVOKE_STATIC`. `InvokableTable` host-side only; runtime native table.

---

## 13. `before` / `after`

**Current seed:** `OpSpec.before`/`after`, `Hook -> None`, `before->stmt->after`, statements only, noop default, no `Directive`, no `Machine.before/after`. Only spike uses in-tree.

**Target:** dropped. Not central. Not `Machine.before/after`.

**Narrow-only reintroduction** per `mxcore/docs/VISION.md` §2.1.7 if ever needed:
- `OpSpec.before/after`, not `Machine.before/after`.
- `-> None`.
- `before->exec->after`.
- own `Activation` slots / own scope.
- no effects / `YIELD`.
- no `Directive` override; veto by `raise`.
- no cross-tag ordering.
- statements-only or explicitly expressions.
- include hook presence in `op_fingerprint`.
- snapshots store `bind(unit,node)`, not hook identity.
- independent of `validate`/`link_check`.
- prefer inside `enter`/`exec`/`resume`.
- observability better via `EffectSink`/effects/`UnwindStack`/trace/journal.

---

## 14. Fuel + snapshots

**Fuel** observable: one per statement, per loop iteration, per call entry. `Machine.run(fuel)` resets; `SUSPENDED+budget`; suspend-and-resume equivalence; not exact counts. `MachineLimits`. No unmeasured perf claims.

**Snapshots:** unit content hash + node ids; not op ids/bit positions/hook identity. Rebind; fail closed; `op==bind`; fingerprints; `UnwindStack` codec; scope snapshot. No `Machine.edit`; generation. `test_edit_keeps_cursor_identity` Track-A-only on current `mxcore.core`; not required on target `mxlang`.

---

## 15. Provider model

Provider returns `OpSpec`s + effect kinds; merges; freezes. Hard duplicate. No kernel edit. No `Machine` edit. No grammar edit. No `check:Int`. No context. `validate` facts bag; runtime effects. `mxactors` provider; `mxdb` provider; `mxdb-pg`; `mxpersist`; `mxcore` assembly. No `mxlang.db/std`. `mxdb-mongo` deferred. No cycles; nothing depends on `mxcore`.

---

## 16. What is **not** redundant

- kernel five things;
- ownership contract (`validate`,`eval`,`exec`,`enter`,`resume`,`unwind`);
- `Directive`;
- `Activation`;
- `UnwindStack`;
- `Value`, `Fault`;
- `Effect`,`EffectResult`,`EffectPart`,`EffectSink`;
- `Unit`,`Program`;
- `Registry`,`OpSpec`,`op_table`,`native_table`;
- `Symbol`,`Callable`;
- `Capability`;
- scope;
- `MachineLimits`, fuel;
- load facts;
- `CATCH`,`FINALLY`;
- `op_fingerprint`,`native_fingerprint`,content hash;
- provider freeze;
- no hidden I/O.

**Only central knowledge + duplicated state + duplicated phases + invented names are redundant.**

---

## 17. `mxlang` source changes (later; not in this doc)

`program.mojo`, `registry.mojo`, `frames.mojo`, `machine.mojo`, `grammar.mojo`, `checks.mojo`, `builtins.mojo`, `effect_result.mojo`, `fault.mojo`, `native_ctx.mojo`, `natives.mojo`, `invokables.mojo`, `binding.mojo`, `edit.mojo`, `ops_*`, `tools/mxrun`. No `src/`. No `mxactors` in `mxlang`. No `mxdb` in `mxlang`.

---

## 18. M1 implementation order + test plan

**Order (`mxcore/docs/VISION.md` §9):**

0. **Track A oracle first:** corpus runner + import guard + `mxcore.core` baseline.
1. Additive `OpSpec` + freeze + `op_fingerprint`.
2. `Activation` + `Directive` + `UnwindStack`.
3. Slim `Effect`.
4. `Unit`/`Program` + entry + callable unification.
5. Declarative attrs + `symbol:<kind>` + `link_check`.
6. Native table + fuel.
7. Provider proof.
8. Baseline rerun + snapshot + docs.
9. **M1.5**; then **M2**.

**Tests:**

- `pixi run test` standalone only `mxtree`.
- conformance corpus vs `mxcore.core`.
- per-tag `validate`,`eval`,`exec`,`enter`,`resume`,`unwind`.
- noop/absent measurement.
- leaf rule; unwind; `FINALLY`; `CATCH subcode=`.
- `op==bind`; fingerprint; snapshot round-trip; no `Machine.edit`.
- no kernel-edit provider; `GET_DOCUMENT` no `DocStore`; `mxactors` provider.
- duplicate error; no `main=`; no privileged root; no `check:Int`; no kernel `CAP_*`.
- fuel suspend/resume.
- import guard no `mojobox`,`mxcore`,`mxdb*`,`mxactors`,`mxpersist`,`mx_http`.
- no unmeasured perf claims.

**No `mxlang` code changes in this document.**

---

## 19. `DESIGN_LOG.md` append-only policy

Use `mxlang/docs/DESIGN_LOG.md`. **Append-only.** Never delete. Corrections append. `DESIGN.md` = current synthesis; `mxcore/docs/VISION.md` = normative; log = nothing lost.

Append on vocabulary adopted/rejected, field proposed/removed, simplification, conflict, decision, correction, retreat, restart, open question, test needed.

**Restart condition:** if something is removed, log why, what breaks, what must be restored; restore requires re-proof against corpus + invariants.

---

## 20. Current seed mapping

`Doc→Unit`; `Program→Program`; `Frame→Activation`; `Signal→Directive`; `StepResult→Directive`; `check:Int→validate`; `Registry.checks→remove`; `stmt+expr→exec/eval`; `CheckFn→validate`; `Hook→narrow-only before/after`; `before/after→target drop`; `Machine.edit→remove`; `DOC_PROGRAM/DOC_RULES→kind`; `DOC_RULES→remove`; `rule_defs→remove`; `rules→remove`; `graph_mode→per-Unit`; `main=→entry argument`; `FR_*→op-defined`; `FrameRule→remove`; `SIG_*`,`CTL_*→remove`; `_push_*`,`_advance_*`,`_finish_*`,`control_kind`,`frame_rule→remove`; `DOC_PROGRAM`/`DOC_RULES`→`Unit.kind`; wide `Effect→slim`; `CAP_*→names/bits`; `InvokableTable→native table`; `mxlang.db→mxdb`; `mxlang.std→standard registry`.

Not adopted: `ValidateFn`,`kind_flags`,`NativeEntry`,`OpEntry`-collapse,`Dialect`,`TagSpec`,`Module`,`Image`,`Document`(program),`DocumentKind`,`Compiled`,`main=`,`Task`,`mxlang.db`,`mxlang.std`,`mxlang.kernel`,`mxwork`,`mxdb-mongo`.

---

## 21. Appendix A — lay explanation: `Unit`, `Program`, `OpSpec`/`OpEntry`, `Registry`

This is the **corrected, polished** version of the `/tmp/explain.md` draft. It is **not a new document**; it lives here under one header. `/tmp` is scratch. **No compiler knowledge required.**

### 21.1 Two-file intuition

File A `greeting.xml`:

```xml
<workflow name="greet">
    <PRINT>Hello</PRINT>
    <CALL rule="calculate"/>
</workflow>
```

File B `calculations.xml`:

```xml
<xrules>
    <xrule name="calculate">
        <PRINT>Calculating...</PRINT>
    </xrule>
</xrules>
```

*(Illustration; `/tmp` uses `<CALL name="calculate"/>`, current `mxlang` shipped `CALL` uses `rule=`; exact target `CALL` attr remains a detail. Two XML files. One refers to something defined in another.)*

Before execution, runtime must: read both; know tags; validate; find `calculate`; pick start; use same frozen operations.

**Some work belongs to an individual file. Other work requires looking at all files together.** That distinction is `Unit` vs `Program`.

### 21.2 `Unit` — one prepared XML source

A **`Unit`** is **one source file/string after parse + prepare**. It packages related data together so they can't accidentally get separated. Not whole app. Not a `Module`. Not `Document`.

**Simplified target (not current code):**

```text
Unit {
    tree
    kind
    binding
    symbols
    name              // diagnostics/entry; `origin` in draft is optional source id
    content_hash      // snapshot identity
}
```

- **`tree: XMLform`.** Actual XML structure.
- **`kind`.** Registered kind of unit. `<workflow>` vs `<xrules>` vs provider. VISION says target `kind` = dense op id of root tag. **No hardcoded `<workflow>` root.**
- **`binding`.** `node id -> dense op id`; `-1` for non-tags if single list. **Current seed differs:** `Binding{doc,stmt_ops,expr_ops,node_keys}`; only `POS_STMT`/`POS_EXPR`; root `POS_DECL` not bound; `node_keys` snapshot.
- **`symbols`.** Names this unit exports/defines; `Symbol` name + target.
- **`name`.** Source name; duplicate callable diagnostics.
- **`content_hash`.** Fingerprint source; detect change before restoring snapshot.

### 21.3 `Unit.kind` vs `binding[root]`

`kind` separate? If `kind == op(root)` **and** `binding` includes root, **duplicate**. Keep one source. **But current seed isn't target:** no `Unit.kind`; root `<workflow>` `POS_DECL` not bound. Possible `kind` separate + executable-only binding; or derive `kind`; or `kind` registered unit kind + every-node binding. **Review candidate; not proven redundant.** Don’t drop `kind` without checking `root`, unit registration, symbols, default entry, `workflow`/`xrules`/`xrule`, provider kinds.

### 21.4 Why not just keep XML tree?

If tree + binding separate, tree can change and binding stale → wrong op. `Unit` keeps tree + binding + symbols + kind + source identity together. Keeping related data together; not compiler magic.

### 21.5 `Program` — all files together

A **`Program`** is complete assembled linked program ready to execute.

**Simplified target (not current code):**

```text
Program {
    units
    symbols              // global callable lookup
    op_table
    native_table
    op_fingerprint
    native_fingerprint
    default_entry?
}
```

- `units`: all `Unit`s; one or many.
- `symbols`: `Dict[String,Callable>` global; `Unit.symbols` local per file. `<CALL ...>` finds callable; duplicate global hard error.
- `op_table`: shared dense operations; `ArcPointer` shares immutable table; not operation itself.
- `native_table`: shared pure Mojo/host helpers; e.g. `Json.parse`; **not** XML tag.
- `op_fingerprint`: op table compatibility; prevent `12` changing `PRINT`→other.
- `native_fingerprint`: native table compatibility.
- `default_entry`: optional; else explicit `Machine(entry=...)`/`mxrun --entry`; default unique callable→unique workflow→error; **no `main=`.**
- `Registry` **not** field.

### 21.6 `Registry` — catalogue, then freeze

`Registry` = available **`OpSpec`** rows + registered unit kinds + capabilities + natives. Standard tags `PRINT`,`SET`,`GET`,`IF`,`WHILE`,`CALL`,`RETURN`,...; providers add `GET_DOCUMENT`,`PUT_DOCUMENT`,`SCAN`,`SEND`,...; **no `Dialect`.**

After registration, **`freeze()`**: sort; hard duplicate; dense op ids; capability bits sorted; `op_table`; `native_table`; fingerprints; immutable. Units bind against finalized ids. Program records which frozen tables it was built against.

### 21.7 `OpSpec` vs `OpEntry` — authoring vs frozen dispatch

Draft called third structure `OpEntry`. Correctly separate:

- **`OpSpec`**: authoring record provider registers.
- **`OpEntry`**: frozen hot-path entry in `op_table`. Exact Mojo TBD.

`/tmp` shows `OpEntry` fields; **not verbatim VISION.**

**VISION `OpSpec`:** `tag`,`pos`,`attrs`,`grammar`,`validate`,`eval`,`exec`,`enter`,`resume`,`unwind`,`activation_slots`,`caps`,`effects`,`root`,`opaque_children`,`opens`,`needs`.

**Correct names:** `validate`, not invented `ValidateFn`; current `CheckFn`; no `ExecFn`/`EnterFn`/`ResumeFn`/`UnwindFn`/`EvalFn` unless adopted; `caps` not `CAP_*`; `effects`, not invented `effects_mask`; `Native`, not invented `NativeEntry`.

### 21.8 What each lifecycle field means

- **`tag`.** Concrete uppercase name. Not kernel hot-path string matching.
- **`pos`.** allowed position (statement/expression/unit/clause). **Reconsiderable** under strict self-validation + `eval`/`exec` split. Current `POS_*` + `stmt_ops`/`expr_ops`.
- **`validate`.** tag-owned load-time check. No `check:Int`. Noop allowed.
- **`eval`.** expression → `Value`. Pure/hot. Not every tag. Not fake noop.
- **`exec`.** statement → `Directive`. Inline leaf. Not every tag.
- **`enter`.** initialize activation → `Directive`. Simple leaves don’t need. Noop `DONE`.
- **`resume`.** child/effect finished → `Directive`. Noop `DONE`.
- **`unwind`.** `RETURN`/`BREAK`/`CONTINUE`/fault → `Directive`. Noop `PASS`.
- **`activation_slots`.** remember integer state. Fixed `s0..s2`. **Reconsiderable redundancy**; kernel needn’t prescribe.
- **frozen capability check / `caps_mask` name.** capability bits checked. Tag-owned `caps` + frozen check. **Kernel safety; not automatically redundant. `caps_mask` name reconsiderable; no kernel `CAP_*`.**
- **`effects`.** kinds it may emit. **`effects_mask` invented; reconsiderable.** `YIELD` carries kind.
- **`opaque_children`.** generic walker shouldn't interpret children. **Reconsiderable** if no central walking.
- **`opens`.** opens activation. **Reconsiderable redundancy** if `enter` returns `PUSH` vs `DONE`.
- **`root`.** can be unit root.
- **`needs`.** load facts. Reconsiderable.
- **`op`.** cached op id; `op==bind(unit,node)`.
- **`cursor`.** child index.
- **`scope`.** scope handle.

### 21.9 Three responsibilities not mixed

1. **`Unit`.** What one XML source contains + executable nodes + local symbols.
2. **`Program`.** How files fit together + global names + start + shared frozen tables.
3. **`Registry`/`OpSpec`/`OpEntry`.** What operations language supports + tag-owned behavior + dispatch.

### 21.10 Lay analogy

- `Registry` = catalogue of available instructions, finalized.
- `Unit` = one prepared source file.
- `Program` = combined linked application.
- `Machine` = execution engine.

Like compiler/linker/runtime **rough analogy only**; not necessarily conventional compiler. **Proposed architecture; not fully implemented/proven.**

---

## 22. Appendix B — request with XML code → `Unit` / `Program` mapping

**Not implemented yet.** This is target pipeline, not claim `mxlang` accepts arbitrary request XML today. `mxlang` performs no I/O. A host/front-end receives request; `mxlang` receives already-available program source(s).

### 22.1 What counts as program vs data?

- **Program XML**: source to run; root tag registered; tags known; will become `Unit`.
- **Data XML**: `$in`,`$msg`,`$out`,scratch,DB row; not program source; `Document` reserved; doesn’t create `Unit`.
- **Unknown tag** = static fault; no runtime fallback.

### 22.2 Current shipped `mxlang` mapping (evidence)

Current `mxlang/mxlang/program.mojo`:

- `Program(program:XMLform, rules:Optional[XMLform], registry?)`.
- program `<workflow>`; rules `<xrules>`; **no `Unit`**.
- `Doc{tree,label,registry}`; `DOC_PROGRAM`,`DOC_RULES`.
- `validate_all(program,rules_tree,registry)`.
- `make_nodes(program)`.
- `make_binding(program,DOC_PROGRAM,registry)`.
- `make_entry(program,nodes)`.
- `make_rule_defs(rules_tree)`.
- `nodes`, `entry`, `graph_mode`, `rule_defs`, `binding`, `registry`.
- `rules` separate; `rule_defs`; `graph_mode`; no global callable table as target.
- `graph_mode = len(nodes)>0`.
- **`main=` is not current `mxlang` seed**; current `workflow` allows `entry=` for graph start and `make_entry` uses `workflow entry=`, `<start>`, `<node>`; target removes `main=`.
- Current `Binding` not `List[Int>` every node.
- `mxrun` CLI parses XML file; `mxlang` itself doesn’t fetch.

### 22.3 Target mapping when a request supplies XML code

1. **Receive source(s).** Host passes raw XML string(s)/already parsed `XMLform`. Not network/file I/O in `mxlang`.
2. **Parse once.** `mxtree` builds `XMLform`. No repeated serialize/reparse.
3. **Registry first.** Standard + provider `OpSpec`s registered; **`freeze()`** before binding.
4. **Split sources into units.** One XML source → one `Unit`. Two files → two `Unit`s. Even one file has `Program` + `Unit`.
5. **Determine `Unit.kind`.** Registered root kind; `<workflow>`,`<xrules>`,`xrule`,provider. No hardcoded workflow-only. `Unit.kind` duplicate question with `binding[root]`.
6. **Name/origin.** source name + optional `origin`/`name`; **`content_hash`.**
7. **Validate shape.** `validate` per tag; `pos`,`attrs`,`grammar`,`root`,`opaque_children`.
8. **Resolve references.** `CALL`,`next`,`symbol:<kind>`,graph `entry=`,unit kinds,global callables. Current `CALL rule=`; `/tmp` `name=` illustration.
9. **Build `binding`.** `node_id -> op_id`; `-1` non-tags if single list. Current separate `stmt_ops`,`expr_ops`,`node_keys`.
10. **Collect symbols.** `Unit.symbols`.
11. **Merge globally.** `Program.symbols`.
12. **`link_check`.** duplicate globals; local/global collision; arity; param names; graph targets; no shadowing.
13. **Snapshot identity.** unit content hash + node ids.
14. **Select entry.** argument; `default_entry`; unique callable→unique workflow→error. Graph `entry=` inside callable is separate. No `main=`.
15. **Build `Program`.** units + symbols + `op_table` + `native_table` + `op_fingerprint` + `native_fingerprint`.
16. **Run `Machine`.** `machine.resume`, `Effect` etc. No `Machine.edit`.

### 22.4 Mapping example

```text
Request XML (File A) -> XMLform -> Unit A(tree,kind,binding,symbols=greet,name,content_hash)
Request XML (File B) -> XMLform -> Unit B(tree,kind,binding,symbols=calculate,name,content_hash)

Unit A.symbols + Unit B.symbols -> Program.symbols{greet,calculate}
<CALL rule="calculate"> in Unit A -> resolve -> Program.symbols["calculate"]
Unit A.binding + Unit B.binding + frozen op_table -> executable nodes
Frozen Registry -> Program.op_table + native_table + fingerprints
entry argument/default -> Program.default_entry or Machine(entry=...)
Machine(Program) -> run
```

### 22.5 No request side effects hidden

Parsing/validation/binding can fail statically. Runtime side effects are `Effect`s. A DB tag in request doesn’t access DB unless provider + effect sink + caps; `mxlang` itself doesn’t. `mxlang` not actors. No `mxwork`.

---

## 23. Workflow and XRule syntax decisions

These are the target-provider decisions (implemented by `mxlang::Workflow` and
`mxlang::XRule`). Exact spellings may still evolve; behavior is normative for
the target path.

### 23.1 `task`

- The only graph declaration is `<task name="...">`. The name is arbitrary and
  carries no type: a decision is a task with an `IF` and `next` edges.
- `<task>` is a **top-level child of `<workflow>` only**. A task inside a task
  is a `static` fault. A task body is statements/expressions, never another
  task. Use `CALL` for nesting.

### 23.2 Workflow shapes

Two shapes, never mixed:

- **Block workflow** (no tasks): executable children are statements, as in
  `<workflow name="hello"> <SET .../> </workflow>`.
- **Task graph** (any task): executable top-level children are tasks only;
  entry selects a task.

Executable statements and tasks in the same workflow are a static error.
Declarations (`<xrule>`) may appear in either shape.

### 23.3 Entry

- `entry="name"` selects the start task.
- If omitted: a task named `start` if present; otherwise the only task if there
  is exactly one; otherwise a `static` fault.
- Default entry is never "document order" for multi-task workflows.

### 23.4 `next`

- `<next to="name"/>` is an **immediate goto**: the rest of the task body does
  not run; loops are exited.
- A task with no `next` ends the workflow. `HALT`/`RETURN` also end it.
- `CALL` is the only construct that joins back; `next` never returns.
- Cycles are allowed and bounded by fuel.
- **Multiple executed `next`s are restricted.** A second `next` while one is
  pending (for example a `next` in `FINALLY` after the body jumped) faults
  `state: multiple NEXT`. In normal flow the first `next` jumps immediately, so
  this only matters for unwind-time overrides.

### 23.5 `xrule`

- There is no `<xrules>` wrapper. `<xrule name=... params=...>` may appear
  anywhere in a unit, including inside a task body, mixed with statements and
  expressions.
- `<xrule>` is a declaration: when encountered on an execution path it is a
  no-op. Its body runs only when entered by `CALL`.
- Symbols are global to `Program`; a collector scans the whole unit tree, so an
  xrule declared inside a task is callable from other units.
- `params` are validated when the xrule is entered: every named parameter must
  be bound by a `CALL` `<ARG name=...>`; otherwise `static: xrule ... missing
  ARG ...`.
- Duplicate xrule names are a `link_check` duplicate-symbol error.

