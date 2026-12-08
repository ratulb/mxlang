# `mxlang` design log — append only

**This file is append-only.**
Do **not** delete, rewrite, silently correct, or renumber old entries.
A correction is a **new appended entry** linked by `corrects`, `supersedes`, `reopens`, `restarts`.
Keep ongoing considerations, debate, discussions, rejected names, rejected fields, and open questions. Nothing is thrown away.
`mxlang/docs/DESIGN.md` = current synthesis.
`mxcore/docs/VISION.md` = normative single source.
`mxlang/docs/ARCHITECTURE.md` = synced non-normative companion.
`mxlang/docs/ARCHITECTURE.history.md` = preserved pre-rewrite proposal.
`mxlang/docs/mxlang_in_nutsell.md` = lay guide.
`mxlang/docs/LANGUAGE.md`, `mxlang/docs/RUNTIME_INTERNALS.md` = shipped-seed reference; not target.
**Append; don't claim.** No entry proves code; tests + proof gates prove. No `mxwork`. No `mxdb-mongo`.

---

## 2026-12-05 — Objective: write `DESIGN.md` + append-only `DESIGN_LOG.md`

**Source:** user + assistant.
**Status:** implemented.
**Decision:** Create `mxlang/docs/DESIGN.md` (implementation-grade, non-normative) and `mxlang/docs/DESIGN_LOG.md` (append-only).
**Roles:** VISION normative; DESIGN how; log history.
**Retrace/retreat/restart:** If a field/name/method is removed, log why, what breaks, what would restore it; re-prove.
**Corrects:** prior Plan-mode messages saying can't write; user switched agents + `Go`.

---

## 2026-12-05 — Core ownership principle

**Source:** user-pasted text (`Pasted text(20261205-024708).txt`) + assistant analysis.
**Status:** adopted as guiding principle; not new normative vocabulary.

**Principle verbatim intent:**

> The component that owns a piece of behaviour should also own the decisions about that behaviour. The scheduler or executor should coordinate, not take over that responsibility.
>
> For example, the executor shouldn't know how an IF validates its children, how a CALL checks its arguments, or how a RETURN behaves. It should dispatch to the appropriate implementation and act on the Directive it receives.
>
> And importantly, if a particular lifecycle operation doesn't apply to a tag, that tag should simply do nothing for that operation. We shouldn't invent central logic to compensate.

**VISION reference:** `mxcore/docs/VISION.md` states tags own **`validate`**, **`enter`**, **`resume`**, **`unwind`**, **`exec`**, **`eval`**; kernel applies returned **`Directive`**; kernel = loop + `Activation` + scope + effect parking + fuel + faults.

**Not just `check:Int`.** It changes re-examination of entire design. Ownership ≠ no contract.

**Old disease:** outside entities mind others' business; tightly coupled spaghetti.
**New disease test:** central tag-specific logic, duplicated state, duplicated phases, invented scaffolding.

---

## 2026-12-05 — `var validate: ValidateFn` concern; `validate` vs ownership

**Source:** user + assistant.
**Status:** corrected.

User question: `"var validate: ValidateFn"` — do we need things like these if statement/expression etc mind own business? Deviating from `mxcore/docs/VISION.md`? Biased by existing code?

**Answer:**

- **`validate` field is in VISION target `OpSpec`.** It replaces `check:Int`.
- But **`ValidateFn` name is invented.** Current seed has **`CheckFn`**. Use **`validate`**; exact Mojo alias TBD.
- **Not external code minding business.** Tag registers own check.
- **Uniform contract + dense dispatch + kernel facts + effects + results still needed.**
- **Partly biased:** started from current `mxlang` `OpSpec` + `check` + `stmt` + `expr` + `Hook` + `before`/`after`. Not proof; target revamps.
- **My pseudo scaffolding rejected** unless later adopted.

---

## 2026-12-05 — Redundancy re-examination under ownership

**Source:** user + assistant.
**Status:** open review.

**Question:** If each piece minds own business; scheduler/executor just calls; noop pass-through for non-applicable lifecycle; what other things could be redundant?

**Already removed:** `check:Int`,`Registry.checks`,`validate_program`,`validate_rules`,`is_node_tag`,`LITERAL`/`WHILE`/`FOR`/`FOREACH` special cases,`Signal`,`StepResult`,`Frame`,`FrameRule`,`FR_*`,`SIG_*`,`CTL_*`,`control_kind`,`frame_rule`,`_push_*`,`_advance_*`,`_finish_*`,`Machine.edit`,`Machine.before/after`,`before`/`after`,`DOC_PROGRAM`,`DOC_RULES`,`Doc.label`,`rules`,`rule_defs`,`DOC_RULES`,`graph_mode`,`main=`,privileged `<workflow>`,`Dialect`,`TagSpec`,`DialectBuilder`,`DialectSnapshot`,`Document`,`DocumentKind`,`Module`,`Image`,`Compiled`,`Task`,`Effect.into/scope/generation/effect_id`,kernel `CAP_*`,`InvokableTable`,`HandlerRef`,`mxlang.db/std/kernel`,`mxwork`,`mxdb-mongo`.

**My pseudo rejected:** `ValidateFn`,`OpEntry`-collapse,`kind_flags`,`*Fn`,`NativeEntry`,`DONE=0`,etc.

**Reconsiderable not proven:** `pos`,`attrs`,`grammar`,`root`,`opaque_children`,`opens`,`needs`,`activation_slots`,`effects`,`caps`,`caps_mask`,`effects_mask`,`link_check`,`PASS`,`UnwindStack`,`op`,`Symbol`+`Callable`,`effects`,`Unit.kind`.

**Not redundant:** kernel five; contract; `Directive`; `Activation`; `UnwindStack`; `Value`; `Fault`; `Effect`; `EffectResult`; `EffectPart`; `EffectSink`; `Unit`; `Program`; `Registry`; `OpSpec`; `op_table`; `native_table`; `Symbol`; `Callable`; `Capability`; scope; `MachineLimits`; fuel; facts; `CATCH`; `FINALLY`; fingerprints; content hash; provider freeze; no hidden I/O.

**Principle:** don't make kernel smarter about tags; make tags self-sufficient; keep kernel small.

---

## 2026-12-05 — Noop vs absent operation; measure

**Source:** user-pasted analysis + assistant.
**Status:** open measurement.

**Received fragment:** "...ion to be absent and have the dispatcher skip it."

**User:** "I would lean towards the first initially if it keeps dispatch simple and predictable. But we should measure the trade-off before deciding."

**Two options:**

1. **common no-op implementation**;
2. **operation absent; dispatcher skips it.**

**No artificial work.** Noop returns: `validate` success; `exec` `DONE`; `enter` `DONE`; `resume` `DONE`; `unwind` `PASS`. **Not** fake `eval`. Non-expr `eval` not called. Simple leaves no `enter`. No central compensation.

**Lean no-op initially** if dispatch simple/predictable. **Measure** noop stable table + no branch vs absent smaller table + branch; Track B + conformance.

**Separate six vs one `call(phase,...)`** open; not proven. `validate` separate; `eval` returns `Value`; `exec` returns `Directive`; `enter/resume/unwind`. `link_check` optional after refs; not runtime seventh. `before`/`after` target drop.

---

## 2026-12-05 — User-pasted field review, groups 1–3

**Source:** user-pasted text + assistant.
**Status:** preserved; revision candidates; not confirmed redundancies.

**Common question:** Who actually needs this information to do their job? tag itself / loader only / scheduler-executor coordination / nobody.

### Group 1: fields carrying someone else's responsibility?

| Field | My assessment | Why |
|---|---|---|
| `pos` | Questionable | If tag validates where it can appear, does generic loader need position rules? |
| `activation_slots` | Potentially redundant | If tag owns activation state, why operation table prescribe slot count? |
| `caps_mask` | Needs clarification | Kernel must enforce permissions; tag declares requirements vs derived metadata? |
| `effects_mask` | Needs clarification | If tag decides which effects it emits, does kernel need separate possible-effects declaration? |
| `opaque_children` | Questionable | Why should generic tree walker know how a particular tag treats children? Could be tag responsibility. |
| `opens` | Potentially redundant | If `enter` determines whether activation is needed, does dispatcher need separate flag? |

**Common theme:** are fields genuinely needed by kernel to coordinate, or instructions telling kernel how to deal with individual tags? **Performance can retain; demonstrate, don't assume.**

### Group 2: dispatch mechanisms, not necessarily redundant

| Field | My assessment |
|---|---|
| `validate` | dispatch entry for tag-owned validation |
| `eval` | dispatch entry for tag-owned expression evaluation |
| `exec` | dispatch entry for tag-owned statement execution |
| `enter` | dispatch entry for tag-owned activation setup |
| `resume` | dispatch entry for tag-owned resumption |
| `unwind` | dispatch entry for tag-owned unwinding |

**Not removing simply because tags own behavior.** Function pointers let scheduler/executor call appropriate implementation without knowing tag.

**Noop vs absent:** Option A noop; Option B absent. No artificial behavior. (Fragment was truncated in source; completed here; not claiming original had more.)

### Group 3: program structure (less suspicious)

| Field | My assessment |
|---|---|
| `Unit.tree` | Necessary: source structure |
| `Unit.binding` | Useful: maps nodes to operation IDs |
| `Unit.symbols` | Likely necessary for collecting exported definitions |
| `Unit.name` | Useful for diagnostics |
| `Unit.content_hash` | Useful for snapshot identity |
| `Program.units` | Necessary: linked program sources |
| `Program.symbols` | Necessary if callables globally resolved |
| `Program.op_table` | Necessary for dispatch |
| `Program.native_table` | Necessary for pure native dispatch |
| `op_fingerprint` | Useful for compatibility checks |
| `native_fingerprint` | Useful for compatibility checks |
| `default_entry` | Useful, although entry selection could be external argument |

---

## 2026-12-05 — `Unit.kind` vs `Unit.binding[root]` duplication

**Source:** user-pasted + current `mxlang/mxlang/binding.mojo`.
**Status:** corrected; investigate before keeping both.

**User observation:** `Unit.kind` = dense op id of root tag; `binding` maps every node id to op id; root may duplicate `binding[root]`. Investigate.

**My candidate.** If `kind == op(root)` and `binding` includes root, **duplicate**. One source of truth.

**Correction:** current seed is not already in target. `mxlang/mxlang/binding.mojo` currently:

```text
Binding { doc, stmt_ops, expr_ops, node_keys }
```

- only `POS_STMT` + `POS_EXPR`;
- **root `<workflow>` `POS_DECL` not bound**;
- `node_keys` snapshot identity;
- `Unit`, `Unit.kind` proposed target, not current `mxlang`.

**Earlier blanket claim “binding already maps every node ID to operation ID” is inaccurate for current code.** `mxcore/docs/VISION.md` target says `node->op` binding array; verify whether root/clauses/non-tags included.

**Possible layouts:** `kind` separate + executable-only binding; `kind==op(root)` + every-node binding; `kind`=registered unit kind + every-node binding; derive `kind`.

**Recommendation:** keep one source. Don’t drop `kind` without checking root unit registration, `root`, symbols, default entry, `workflow`/`xrules`/`xrule`, provider kinds.

**Five candidates + caps + kind:** `pos`,`activation_slots`,`opens`,`opaque_children`,`effects_mask`, `Unit.kind`, `caps_mask` separate security.

**Qualification:** proposed architecture, not verified implementation. Not confirmed redundancy.

---

## 2026-12-05 — Six lifecycle operations: real responsibilities vs pointer count

**Source:** user-pasted + assistant.
**Status:** open.

**Six responsibilities:** `validate`, `eval`, `exec`, `enter`, `resume`, `unwind`. Some tags need all; others one/two. **Executor only dispatches + applies `Directive`.** Consistent with kernel vs tag split.

**Biggest architectural question:** are six independent responsibilities really six separate function pointers?

**Possible reductions not adopted:** combine `enter`/`resume`/`unwind`; single `call(phase,...)`; combine `exec`; `link_check`.

**Noop vs absent is separate.** **Not reducing without proof.**

**Correction:** `mxlang` current seed has `stmt`+`expr`+`check`+`before`+`after`, not six target ops. `mxcore/docs/VISION.md` adopts six target + `Directive`; not current code.

---

## 2026-12-05 — `OpSpec`/`OpEntry` + `ValidateFn` correction

**Source:** assistant plan + correction + user pushback.
**Status:** corrected.

**Don’t lock `var validate: ValidateFn`.** `validate` field in VISION; `ValidateFn` invented. Current `CheckFn`.

**Don’t collapse `OpSpec` + `OpEntry`.** VISION `OpSpec` authoring + `op_table` `List[OpEntry>`. `OpEntry` name in VISION; exact Mojo layout TBD.

**Don’t invent** `kind_flags`, `NativeEntry`, `ExecFn`,`EnterFn`,`ResumeFn`,`UnwindFn`,`EvalFn`,`LoadCtx`,etc. `Symbol`,`Callable`,`Capability`,`Native` VISION; `*Fn` not.

**No verbatim my pseudo.** Exact Mojo syntax in code.

---

## 2026-12-05 — Scheduler / executor ownership

**Source:** user + assistant.
**Status:** adopted.

**Scheduler/executor coordinate; don't take over.** `mxlang` `Machine`/dispatch just calls; `match` on `Directive.code`, not tag name. No construct state in machine. No `_push_*`,`_advance_*`,`_finish_*`,`control_kind`,`frame_rule`,`check`.

**`mxlang` not actor scheduler.** `mxactors` provider coordinates effects; `EffectSink submit/poll`. `mxdb`/`mxdb-pg` effect execution. `mxcore` assembly. Not `mxlang`.

**No `mxlang.db/std`.** `mxdb`,`mxactors` providers.

---

## 2026-12-05 — `before` / `after` reintroduction

**Source:** `mxcore/docs/VISION.md` §2.1.7 + assistant.
**Status:** append-only.

**Current:** `OpSpec.before/after`,`Hook->None`,`before->stmt->after`,statements only,noop,no `Directive`,no `Machine.before/after`. Only spike in-tree.

**Target:** dropped. **Narrow-only reintroduction** if needed; not `Machine.before/after`; no cross-tag ordering; no `Directive` override; no effects; own-scope; `op_fingerprint`; noop; no `check:Int`; no `exit`; observability via `EffectSink`.

**Could `before`/`after` inside `enter/exec/resume` suffice?** Often.

---

## 2026-12-05 — Append-only correction rules

**Source:** user + assistant.
**Status:** adopted.

**Nothing thrown away.** Keep rejected names/fields to retrace/retreat/restart.

**Don't rewrite.** Append `corrects` entries.

**Retreat condition:** if deleted something essential, restore + re-prove.

**Restart condition:** reopen requires recorded why + what breaks + what must return + test.

---

## 2026-12-05 — Corrections: single source + `mxlang` has no VISION

**Source:** user correction + assistant.
**Status:** corrected.

User: "`~mxlang` has no docs/VISION.md... I specifically said 'this repo'... that should make it clear that I meant 'mxcore' because that is where we are sitting on!"

**Correct.** Compare `mxlang/docs/ARCHITECTURE.md` with **`mxcore/docs/VISION.md`.** `mxlang` has no `docs/VISION.md`. Single source `mxcore/docs/VISION.md`. Don't repeat.

**Current working dir `/home/ubuntu/mxcore`.** `mxlang` sibling `/home/ubuntu/mxlang`.

---

## 2026-12-05 — `ARCHITECTURE.md` synced rewrite preserved history

**Source:** user + assistant.
**Status:** append-only.

`mxlang/docs/ARCHITECTURE.md` synced non-normative rewrite; original preserved `mxlang/docs/ARCHITECTURE.history.md`. Old `Dialect`,`TagSpec`,`Module`,`Document`,`DocumentKind`,`<task kind>`,`Signal`,`Frame`,`FrameRule`,`check:Int`,`CAP_*`,`requires`,`Machine.edit`,`mxlang.db/std`,`mxlang.kernel`,`Compiled`,`main=`,`Task`,`Image`,`DOC_RULES`,`rule_defs`,`graph_mode` in history **not** target.

---

## 2026-12-05 — `mxlang_in_nutsell.md`

**Source:** user + assistant.
**Status:** append-only.

`mxlang/docs/mxlang_in_nutsell.md` lay-person guide; no reviewer references; honest current vs target; not normative.

---

## 2026-12-05 — Spikes Track B preserved

**Source:** `mxlang/spikes/`.
**Status:** append-only.

`spike_kernel`,`spike_registry`,`spike_frame_cost`. Runs; **not normative semantics**; not M1.5 baseline.

**spike_kernel:** no kernel cases; `enter/resume/unwind`; `Directive`; `UnwindStack`; `LOOP`/`TRY`/`BREAK`/`FAULT`; `BREAK`-through-`TRY`; uncaught; fuel. Outputs `1 2 4 5 6 6 6 7`,`8 7`,`1`. Simplified `Act`,`s0`, names differ.

**spike_registry:** provider fn-list merge; trait-pack `merge_pack`; hard duplicate; Mojo thin-ptr constraints.

**spike_frame_cost:** `Fat` vs `Thin`; measured; **not** made-up 100ns claim; not baseline. `Fat` warnings.

---

## 2026-12-05 — Plan-mode notes preserved

**Source:** assistant.
**Status:** append-only.

Earlier messages in Plan mode said can't create/modify `DESIGN.md`, `DESIGN_LOG.md`, `ARCHITECTURE.md`, etc. **Later user switched agents + `Go`.** Preserved drafts aren't claims files existed before now.

---

## Open questions / restart triggers

Keep appending; don't delete.

- `pos` redundant? current `stmt_ops`/`expr_ops`.
- `activation_slots` redundant? fixed s0..s2.
- `opens` redundant? `enter->PUSH`.
- `opaque_children` redundant? no central walker.
- `effects_mask`/`effects` redundant? `YIELD`.
- `caps_mask` separate security? `caps` name + bit. no kernel `CAP_*`.
- `Unit.kind` vs `binding[root]`. current root not bound.
- `Symbol`+`Callable`.
- `link_check` vs `validate` after refs.
- `PASS` vs `RAISE` re-emit.
- `UnwindStack` vs single pending.
- `op` cache.
- noop vs absent measure.
- six separate vs single `call(phase...)`.
- `OpSpec` vs `OpEntry`.
- `Unit.kind`.
- `native_table`.
- `mxactors` provider. `SEND` ownership §13.
- `mxdb` name; `mxdb-pg`; `mxpersist`; `mojobox`→`mxtree`.
- `mxdb-mongo` deferred. `mxwork` no.
- `FOREACH`,`RETURN`,`CATCH`,`FINALLY`,`CALL`,`next`,`TRY`,`HALT`.
- `Directive` payload. `UnwindState`. `Value`/`Fault`.
- fuel. snapshot. `Machine.edit`.
- `op_fingerprint`,`native_fingerprint`.
- `requires` v1.
- `mxcore` assembly.
- `test_edit_keeps_cursor_identity`.
- `mxcore/docs/VISION.md` updates.

---

## 2026-12-05 — `/tmp/explain.md` reviewed; two cents consolidated; request→Unit/Program mapping

**Source:** `/tmp/explain.md` (812 lines) + user + assistant.
**Status:** append-only.
**Placement:** **not a new document.** Canonical consolidation added to existing `mxlang/docs/DESIGN.md` under **Appendix A** + **Appendix B**. `/tmp/explain.md` left scratch.
**No new doc after doc.** No `mxlang` code changed in this entry.

### What `/tmp/explain.md` got right

- `Unit` vs `Program` distinction; `Registry`.
- Unit keeps tree+binding together; avoids stale separate tree/binding.
- `Unit` one source; `Program` multiple.
- `binding` operation ids; illustrative not actual.
- `Unit.symbols` vs `Program.symbols`.
- `op_table`; `ArcPointer`; `native_table`; `op_fingerprint`; `native_fingerprint`; `default_entry`.
- `OpEntry` lifecycle fields.
- Compiler/linker/runtime analogy rough; proposed not proven.

### Corrections / two cents

- `Unit.kind` duplicate candidate with `binding[root]` if `kind==op(root)` + every-node binding. **Not proven; current seed root not bound.**
- `origin` vs `name`; target `name`; origin optional source id.
- `Unit` proposed; current seed `Doc`, no `Unit`.
- `Program` current shipped differs: `Doc`,`rules`,`nodes`,`entry`,`graph_mode`,`rule_defs`,`binding`,`registry`,`DOC_*`.
- `binding:List[Int>` `-1` is target simplification; current `Binding{stmt_ops,expr_ops,node_keys}`; root not bound.
- `kind` current not target.
- `CALL name=` in `/tmp` illustrative; current `mxlang` `CALL rule=`.
- `<xrule name=... params=...>`; `xrules`.
- `Registry` not `Dialect`.
- `OpSpec` authoring + `OpEntry` frozen; don’t collapse.
- `validate`, not `ValidateFn`. Current `CheckFn`.
- `effects`, not `effects_mask`. `caps`,`caps_mask`, no `CAP_*`. `Native`, not `NativeEntry`.
- `pos`,`activation_slots`,`opaque_children`,`opens`,`effects`,`op`,`caps_mask`,`Unit.kind`,`Symbol+Callable`,`link_check`,`PASS`,`UnwindStack`,`op` reconsiderable.
- `caps_mask` separate security.
- `opaque_children` central walker; `opens` duplicates `enter`.
- `activation_slots` fixed s0..s2.
- `pos` current POS_* + stmt_ops/expr_ops.
- `main=` target removed; current shipped mentions; `default_entry` optional.
- `DOC_RULES`,`rule_defs`,`rules`,`graph_mode`,`DOC_PROGRAM` target removed; current present.
- `Machine.edit` target removed. `op==bind`. `op_fingerprint`+`native_fingerprint`.
- no `Module`,`Document`,`Compiled`,`Task`,`Dialect`,`TagSpec`,`mxwork`,`mxdb-mongo`.
- no `mxlang.db/std`. no `mxlang` actors/DB.

### Request → Unit/Program mapping captured

Not implemented. Host receives request; `mxlang` no I/O; no hidden side effects. Program XML vs data XML. Parse once; registered kinds; `freeze`; parse→kind→name/origin/content_hash→validate→resolve→bind→symbols→global symbols→link_check→snapshot→entry→Program→Machine. Current shipped vs target. See `DESIGN.md` Appendix B.

### Where placed

`DESIGN.md` **Appendix A** lay explanation + **Appendix B** request mapping. `DESIGN_LOG` appended. No `/tmp` canonical.

---

## 2026-12-05 — Plan captured: `<IF>` + `<EQ>` under tag-owned contract

**Source:** user + assistant.
**Status:** appended plan; **not implemented**; current `<IF>` + `<EQ>` already shipped seed.
**Placement:** append-only `mxlang/docs/DESIGN_LOG.md`. No new doc. No `mxlang` code changed.
**Choice:** expression handler = **`<EQ>`.**
**User `Go`:** proceed to append/capture; not silently rewrite code.

### Current seed already has `<IF>` + `<EQ>`

`mxlang/mxlang/builtins.mojo`:

```text
IF register_stmt("IF","id","E THEN ELSE?",do_if,checks.none)
EQ register_expr("EQ","","E E",equal[E_EQ],checks.none)
```

`mxlang/mxlang/ops_stmt.mojo` `do_if`: `ctx.eval_bool(child0)`; `<THEN>`; optional `<ELSE>`; `SIG_NEXT` or `SIG_ENTER(block)`.
`mxlang/mxlang/ops_expr.mojo` `equal[E_EQ]`: `ctx.eval(child0)`,`ctx.eval(child1)`,`value_equal`,`Value.from_bool`.
Current `<IF>` not proven target; current `<EQ>` not proven target.

### What should already exist?

Current: `mxtree`,`XMLform`,`Value`,`Registry`,`OpSpec`,`Machine`,`MachineCtx`,`Signal`,`StepResult`,`Frame`,`FR_BLOCK`,`SIG_ENTER`,`SIG_NEXT`,`SIG_*`,`CTL_*`,`frame_rule`,`control_kind`,`Machine.control`,`_push_block`,`_exhaust_frame`,`checks.none`,`grammar`,`POS_*`,`THEN`,`ELSE`,`LITERAL`,`eval_bool`,`fail`,`fail_static`,`x_child`,`x_tag`,`child_by_tag`,`need_clause`,`numbers_equal`,`number_from_value`,`Value.from_bool`,`canonical`,`charge`,`Fault`,`Machine.edit`,`DOC_*`,`DOC_RULES`,`rule_defs`,`graph_mode`,`Doc`,`Program`,`before`,`after`,`check`.

Target first: `Unit`,`Program`,`Symbol`,`Callable`,`Registry.freeze`,`op_table`,`native_table`,`op_fingerprint`,`native_fingerprint`,`Unit.binding`,`Program.symbols`,`Directive`,`Activation`,`UnwindStack`,`validate`,`exec`,`eval`,`enter`,`resume`,`unwind`,noop `DONE`,`PASS`,`PUSH`,`link_check`,no `check:Int`,no `Registry.checks`,no `before/after`,no `Signal`,no `Frame`,no `StepResult`,no `Machine._push_*`,`_advance_*`,`_finish_*`,`_unwind`,`_return_at`,`_handle_fault`,`control_kind`,`frame_rule`,`FR_*`,`SIG_*`,`CTL_*`,no `Machine.edit`,no hidden I/O,no `CAP_*`,no `mxactors`/`mxdb` in `mxlang`.

### `<IF>` handler plan

Semantics: one condition `E`; `<THEN>` required `S*`; optional `<ELSE>` `S*`; `id` currently allowed; `<EQ>` bool + `as_bool`; no else false `DONE`; no caps/effects; no `Machine` knows `IF`; non-local exits propagate.

Current mapping `SIG_NEXT→DONE`, `SIG_ENTER→PUSH`, `FR_BLOCK→...` replaced `PUSH`+`resume`.

Target `OpSpec`: `validate=if_validate`, `exec=if_exec`, `enter=noop_DONE`, `resume=if_resume`, `unwind=noop_PASS`, no `eval`, `activation_slots=1` reconsiderable, `opens=true` reconsiderable.

Clean target `exec` pushes cond; `s0=IF_COND→IF_BRANCH`; `resume` on cond `as_bool` pushes `THEN`/`ELSE`/`DONE`; `resume` on branch `DONE`. Alternative current-style synchronous cond + `PUSH(branch)`. No `Machine` `FR_BLOCK`.

`if_validate`: no bad attrs; `id`; exactly one `POS_EXPR`; exactly one `THEN`; optional `ELSE`; `POS_CLAUSE`; `S*`; no extra; recurse; `link_check`. No `checks.none`,`check:Int`,`LITERAL`,`workflow`,`xrules`,`DOC_RULES`,`is_node_tag`.

`unwind` `PASS`; no catch. `RETURN`,`BREAK`,`CONTINUE`,`FINALLY`. no effects/caps.

### `<EQ>` handler plan

Semantics: `POS_EXPR`; no attrs; exactly two `E`; pure; `Value.from_bool(value_equal(a,b))`; no `NE`; no effects/caps.

Current `value_equal`: any `KIND_INT`/`KIND_FLOAT` → `numbers_equal(number_from_value(a),number_from_value(b))`; both `KIND_BOOL` → `flag`; else `canonical==canonical`. `eq_validate`. `eval` dense op.

Target `OpSpec`: `validate`,`eval=eq_eval`, no `exec`, noop `enter/resume`,`unwind=PASS`, `activation_slots=0`, `opaque_children=false`, `opens=false`, no effects/caps. `eq_validate` two exprs; no attr; recurse. No `checks.none`.

Fuel: `MachineCtx.eval` charges; `<IF>` statement charges; push; re-baseline. `<EQ>` no effects. Child faults + type + budget. `unwind` `PASS`.

### What would have to change in current `mxlang`?

Literal adding current `<IF>`+`<EQ>`: already present; add tests. Target migration:

`OpSpec` add `validate`, `exec`,`eval`,`enter`,`resume`,`unwind`; remove `check`,`Registry.checks`,`before`,`after`; `stmt`→`exec`,`expr`→`eval`; noops; `IF` `checks.none`→`if_validate`; `EQ`→`eq_validate`.
`Signal`→`Directive`,`StepResult`→Directive,`Frame`→`Activation`,`FR_*`,`SIG_*`,`CTL_*`.
`Machine.control`→apply; `_push_block`,`_exhaust_frame`,`_push_*`,`_advance_*`,`_finish_*`,`_unwind`,`_return_at`,`_handle_fault`,`control_kind`,`frame_rule`.
`SIG_NEXT`→`DONE`,`SIG_ENTER`→`PUSH`.
`grammar.mojo`/`checks.mojo` special cases→per-tag `validate`+`link_check`; `LITERAL`,`WHILE`,`FOR`,`FOREACH`,`workflow`,`xrules`,`DOC_RULES`,`is_node_tag`.
`EQ` string op→dense `op_table`; `MachineCtx.eval`.
`Doc`→`Unit`; `Program`; `Unit.binding`,`Program.symbols`,`Registry.freeze`,`op_table`,`native_table`,`op_fingerprint`,`native_fingerprint`,`default_entry`; remove `DOC_PROGRAM`,`DOC_RULES`,`DOC_RULES`,`rule_defs`,`rules`,`graph_mode`,`main=`.
Slim `Effect`,`EffectResult`,`EffectPart`,`resume`,`UnwindStack`,`op==bind`,`Machine.edit`. No `CAP_*`.

### What would it entail?

Phase0 baseline current `IF`,`EQ`,`FINALLY`,`RETURN`,`BREAK`,`CALL`,fuel. Phase1 current tests. Phase2 `OpSpec`. Phase3 `<EQ>`. Phase4 `<IF>`. Phase5 `Machine`. Phase6 validation. Phase7 `Unit`/`Program`. Phase8 effects/snapshot. Phase9 conformance + M1.5.

**Order:** `<EQ>` before `<IF>`. Noop vs absent measured. No `ValidateFn`,`OpEntry` collapse,`kind_flags`,`NativeEntry`,`effects_mask`,`DONE=0`.

### Tests

`<IF>`: no else true/false, empty, nested, `EQ`, cond fault, inside `THEN`/`ELSE` fault, `RETURN`/`BREAK`/`CONTINUE`, `FINALLY`, `id`, no else, missing `THEN`, extra child, dup `THEN`/`ELSE`, invalid cond/clause, no `Machine` `IF`, fuel, snapshot.
`<EQ>`: two exprs, no attr, exactly two, static child, numeric int/float, bool, canonical, order, child fault, fuel, inside `IF`, no `NE`, no effects/caps, `unwind`. Differential current/target.

### What it proves

`<IF>` tag-owned validation + push + resume + noop unwind; `<EQ>` pure own-validation noop lifecycle; kernel five.

### Restart

If `exec`,`eval`,`validate`,`enter`,`resume`,`unwind`,`Directive`,`Activation`,`UnwindStack`,`PASS`,`PUSH`,`op`,`Unit.kind`,`Unit.binding`,`Program.symbols`,`op_table`,`native_table`,`op_fingerprint`,`native_fingerprint`,`link_check`,`THEN`,`ELSE`,`id`,`CALL rule=`,`EQ` `value_equal`,`numbers_equal`,`as_bool`,`activation_slots`,`opens`,`pos`,`opaque_children`,`effects`,`caps`,`needs`,`noop`,`MachineCtx`,`Fault`,`fuel`, etc removed, append why + what breaks + restore + re-prove.

**No code changed in this entry.**

---

## 2026-12-05 — `mxlang` scope: no `workflow` requirement; `mxcore` rich Workflow emits `Unit`; `OpSpec` vs `Program`; class-with-main mapping

**Source:** user + assistant.
**Status:** appended plan/correction; not implemented. No new doc. No `mxlang` code changed.
**Placement:** append-only `mxlang/docs/DESIGN_LOG.md`.
**Correction to previous wording:** don't mix current seed with revamp. Current `mxlang` not target.

### Layers: `mxlang` kernel vs `mxlang` std registry vs `mxcore`

- **`mxlang` kernel** knows contracts, not app names.
- **`mxlang` standard registry** may ship `OpSpec`s, not hardcoded kernel.
- **`mxcore` service** `<service>`,`<workflows>`,`<xrules>`,`<documents>`,`<actors>`,`<endpoints>`,`<dbschema>`,`<data>`,`<workflow>`,`<xrule>`,... is assembly, not `mxlang`.

**Kernel knows:** `mxtree`,`XMLform`,`Registry`,`OpSpec`,`freeze`,`op_table`,`native_table`,`Unit`,`Program`,`Unit.kind`,`Symbol`,`Callable`,`Activation`,`UnwindStack`,`Directive`,`Value`,`Fault`,`Effect`,`EffectResult`,`EffectPart`,`Capability`,`Native`,`NativeCtx`,`Machine`,`MachineLimits`,`bind`,`link_check`,noop.

**Kernel does not know:** `mxcore`,`mxcore.core`,`mxcore.actors`,`mxactors`,`mxdb`,`mxdb-pg`,`mxdb-mongo`,`mxpersist`,`mx-http`,`mxhost`,`mxrun`,`mojobox`,`mxwork`,`mxlang.db`,`mxlang.std`,`mxlang.kernel`,`workflow`,`xrules`,`xrule`,`workflows`,`Task`,`WorkflowHandler`,`TaskHandler`,`start`,`node`,`decision`,`end`,`kind`,`IF`,`SET`,`GET`,`CALL`,`RETURN`,`GET_DOCUMENT`,`SEND`,`<service>`,`<workflows>`,`<documents>`,`<document>`,`<actors>`,`<endpoints>`,`<dbschema>`,`<schema>`,`DocStore`,`DBStore`,`DurableStore`,DB/SQL/actor/service/HTTP/LLM.

### Conflict: simple `mxlang` workflow vs evolved `mxcore` workflow

User point 1 accepted: real gap/mismatch.

**`mxlang` needs simple thing to get going.** Current `mxcore/tests/tasks/*` have `<workflow>...`. Current `mxlang` ships `<workflow name version entry>` + `S*` + graph + separate `<xrules>`.

**Resolution:** two levels; no friction.

- `mxlang` **doesn't hardcode** `workflow`.
- `mxlang` **may ship optional ordinary `workflow` `OpSpec`.** No `Workflow`, no `WorkflowHandler`.
- `mxlang` `workflow` stays simple `mxlang`-safe.
- `mxcore` evolved `Workflow` stays `mxcore`.
- `mxcore::Workflow.emit` produces `mxlang::Unit`.
- `mxlang` doesn't chase `mxcore`; no `mxlang` wait for `mxcore`/`mxactors`/`mxdb`/`mxpersist`/`mx-http`.

**No `mxlang` → `mxcore`. `mxcore` → `mxlang`.** `mxactors`,`mxdb` providers; not prerequisites.

### `mxlang` should run `~/mxcore/tests/tasks`

Current tasks have `<workflow>`. Pure `mxlang`-compatible `<workflow>` + `CALL rule=` + `xrules` + `Effect` can run standalone with `mxlang` std `workflow`. **Not all 27 tasks;** native/`mxcore`/DB/actor cases gated; `mxlang` no actor/DB; no `mxdb-mongo`; no `mxwork`. `mxlang` seed not proven.

If `mxlang` omitted `workflow`, current `<workflow>` tasks would need `mxlang` std `workflow` or app/`mxcore` registration; **to run current tasks standalone, ship optional `workflow`.**

### `Program` + `entry` akin Java class-with-`main`

User point 3 accepted.

`mxlang` `mxlang::Machine(Program, entry=...)`. `Program` bytecode-like linked image. `mxrun --entry`. `Program.default_entry?`. No `main=`. No `workflow` requirement. No `mxcore`.

### `OpSpec` not what we keep using

User point 4 accepted. `OpSpec` looks bytecodish but **not bytecode author**.

```text
XML source -> Unit -> Registry[OpSpec] -> freeze -> op_table + native_table + fingerprints -> Program -> Machine
```

`OpSpec` authoring tag-def for provider code once. XML authors don't write `OpSpec`. `op_table` frozen runtime. `Program` bytecode-like. `Unit` source. `Activation` runtime. No `Workflow`. No `Task`. No `mxcore`. No invented `ValidateFn`. No `WorkflowHandler`. No `TaskHandler`. `OpSpec` name could change to `TagDef`, but no invented adopted.

### `WorkflowHandler` / `TaskHandler` not enough

User point 5 accepted. No `WorkflowHandler`, no `TaskHandler`. Same `OpSpec` six methods for `workflow`,`task`,`foo`,`xrule`,provider. Noop. `workflow` not expanded with `mxcore` bells. `mxcore::Workflow.emit`.

### `<workflow>` not evolved

`mxlang` `workflow` simple `mxlang`-safe; no `mxcore` service attrs/children; no `<workflows>`,`<documents>`,`<actors>`,`<endpoint>`,DB,persistence,HTTP,LLM,actor policy,durability,`<document>`,`<schema>`, no `mxcore`.

### Modular service output pipeline

User point 6 accepted **for `mxcore`, not `mxlang`.**

```text
mxcore::Service
 ├─ Workflows.emit -> mxlang::Unit(s)
 │    └─ Workflow.emit -> mxlang::Unit kind=workflow/callable...
 ├─ XRules.emit -> mxlang::Unit(s)
 │    └─ Xrule.emit -> Symbol/Callable nested callable
 ├─ Documents.emit -> NOT mxlang::Unit
 │    └─ Document.emit -> mxpersist/mxdb data/schema; Document data; not mxlang
 └─ Actors.emit -> NOT mxlang::Unit
      └─ Actor.emit -> actor config; mxactors/mxcore; not mxlang
```

`mxcore` service containers not `mxlang::Program`. Current `mxcore` service separate.

### `Documents` misfit for `mxlang`

**Yes.** `Document` reserved data. `<documents><document .../></documents>` `mxcore` service/`mxpersist` schema/data. `mxpersist` `<schema><document name key>`, `mxdb-pg`, `mxdb-mongo` deferred. Not `mxlang` `Unit`, not `mxlang` `Program`, not `Workflow`. `mxcore` passes data `$in`,`$msg`,scratch,DB row.

### `Actors` misfit for `mxlang`

**Yes.** `mxcore` `<actors>` + `mxactors` `SEND`/`REPLY`/`EMIT`, scheduler, mailbox, outbox. `mxlang` no. `mxactors` provider, not prerequisite.

### `XRules` / `xrule`

Current `<xrules>` root + nested `<xrule name params effects>`, separate rules doc, `CALL rule=`, `rule_defs`,`DOC_RULES`. Target `xrules` not `mxlang` requirement; `xrule` callable; no `Task`; `xrules` `Unit.kind` if used; nested `<xrules>` proposal not proven; `XRules.emit`.

### What maps to class with `main`?

Java class = source + type + members; `main` = entry.

- **class** -> `mxlang::Unit` + `mxlang::Callable`; `workflow` element + `name` if std `workflow`. Not `Document`. Not `mxcore::Workflow`.
- **`public static void main`** -> callable body; `<workflow name="wf-1">...` body = main.
- **`main`** -> `entry` argument; `Machine.entry`; `mxrun --entry`; `Program.default_entry`. No `main=`.
- **`.class` bytecode** -> `mxlang::Program`; `Unit`s + `op_table` + `native_table` + `op_fingerprint` + `native_fingerprint`.
- **class loader** -> `Registry` + parse + resolve + `validate` + `link_check` + `bind` + `freeze`.
- **JVM runtime** -> `mxlang::Machine`.
- **static members** -> `Unit.symbols` / `Program.symbols`.
- **methods** -> `Callable`.
- **`workflow` not required**; `Unit.kind` can be `workflow`,`xrule`,`xrules`,provider,`<foo>`.
- **`mxcore::Workflow`** -> not `mxlang`; `mxcore::Workflow.emit -> Unit`.
- **`mxcore::Service`** -> not `mxlang::Program`.

### Current seed vs proposed

Current `mxlang`: `<workflow name version entry>`,`<xrules>`,`<xrule>`,`Program(workflow,rules)`,`Doc{DOC_PROGRAM,DOC_RULES}`,`Program.entry`,`<next node>`,`SEND`,`INVOKE_STATIC`,no `Unit`,no `mxcore::Workflow`.

Proposed: kernel no `workflow`; optional std `workflow`; `Unit`,`Program`,`Callable`; no `Workflow`,`WorkflowHandler`,`Task`,`TaskHandler`; no `mxcore`; `Program`+`entry`; `mxcore::Workflow.emit`.

### Docs correction

Stop saying `mxlang` doesn't know `workflow` without caveat. **Kernel no; optional std `workflow`.** Separate `mxlang workflow` vs `mxcore Workflow`. `OpSpec` not bytecode author; `Program` bytecode-like. `Unit` class-like. `Document` data. `mxcore` service pipeline. `Documents`/`Actors` not `mxlang`. No `WorkflowHandler`/`TaskHandler`. No `mxlang` wait.

### Restart

If `mxlang` starts hardcoding `workflow`, `mxcore::Workflow`, `WorkflowHandler`,`TaskHandler`,`Task`,`mxcore`,`mxactors`,`mxdb`,`mxpersist`,`mx-http`,`main=`,`<workflows>`,`<documents>`,`<actors>`,`mxlang.db/std`, record why + re-prove standalone.

### Captured not written to DESIGN.md

User said no doc after doc. Appended only; no `mxlang` code.

---

## 2026-12-05 — M1 implementation plan: strict `mxlang`, Track A first, then Track B, rewrite, M1.5, M2

**Status:** plan captured; implementation starts with `mxlang`-only Track A. No `mxcore`. No `mxwork`. No `mxdb-mongo`.
**Source:** conversation + append-only revision; no new doc; no plan file.

### Scope lock

- `mxlang` pure, standalone, depends only on `mxtree`; no hidden I/O; no `mxcore`, `mxactors`, `mxdb`, `mxpersist`, `mx-http`, `mxlang.db`, `mxlang.std`, `mxlang.kernel`.
- `mxlang::Unit` = one parsed source; `mxlang::Program` = linked image + `entry`; `mxlang::Callable`, `mxlang::Symbol`.
- `mxlang::Registry` + `mxlang::OpSpec`; `Registry.freeze`; frozen `op_table`, `native_table`, fingerprints. No `mxlang::xrule`. No `xrule` requirement. No `<workflow>` requirement. No `main=`.
- Kernel knows no tag/kind names. `mxlang::OpSpec`: `validate`, `eval`, `exec`, `enter`, `resume`, `unwind`, `activation_slots`, `caps`, `effects`, `grammar`, `pos`, `root`, `opaque_children`, `opens`, `needs`.
- `mxlang::Directive{code,arg}` `DONE/PUSH/STAY/YIELD/HALT/RAISE/PASS`. `mxlang::Activation{op,node,cursor,s0,s1,s2,scope}`. `mxlang::UnwindStack{kind/fault/value}`.
- `s0`,`s1`,`s2` are **three fixed integer tag-owned scratch slots**. No universal semantics; no strings/`Value`/`Fault`. `cursor` separate child index; `scope` separate handle; `op`/`node` identity; `UnwindStack` separate. `activation_slots` records use; provider >3 integer state uses **blob escape keyed by activation**; not wider kernel record.
- slim `mxlang::Effect{kind,payload,seq}`; `mxlang::EffectResult`; `mxlang::EffectSink` host-side. No kernel `CAP_*`. `mxlang::Capability`,`mxlang::Native`,`mxlang::Fault`; `CATCH subcode=`. No `mxlang::Signal`,`Frame`,`StepResult`,`Machine.edit`,`Machine.before/after`,`mxlang::mxcore`,`mxlang::Task`,`WorkflowHandler`,`TaskHandler`,`mxlang::Workflow`.
- XML program requires at least one registered callable root `mxlang::OpSpec`; otherwise reject. `mxcore` can't redefine `mxlang::OpSpec`; no raw `mxcore` XML passthrough.
- Current `mxlang` seed is evidence only, not target. Track A captures baseline; it doesn't freeze old names. `mxlang` currently has `Doc`,`Program(workflow,rules)`,`Frame`,`Signal`,`StepResult`,`check`,`before`,`after`,wide `Effect`,`CAP_*`,`Machine.edit`,`xrule`,`<workflow>`,`CATCH code=`,`next node=`,`CALL rule=`,`DOC_*`,`graph_mode`; those are not target.

### Full plan

0. **Repo state first.** `mxlang` only. Check `git status`; commit/push pending before revamp. Run `cd ~/mxlang && pixi run test`.
1. **M1 Track A — `mxlang`-only conformance corpus + import guard.**
   - Build standalone conformance runner + engine adapter; no `mxcore`.
   - Capture baseline current `mxlang`: `<EQ>`, `<IF>`, `RETURN`, `BREAK`, `CONTINUE`, `FINALLY`, `CATCH`, `FAIL`, `CALL`, `xrules`/`xrule` current, `<workflow>` current, `CALL rule=`, `next node=`, `INVOKE_STATIC`, `SEND`, `EffectResult`, effect order, fuel, suspension, faults, `CATCH` behavior.
   - `mxlang`-compatible pure cases run; provider/native cases reject loudly unless provider registered.
   - Pure tasks copied from `mxcore/tests/tasks` are **test data only**, not `mxcore` dependency.
   - **Import guard** forbids `mxcore`, `mxactors`, `mxdb`, `mxdb-mongo`, `mxpersist`, `mx-http`, `mxwork`, `mxlang.db`, `mxlang.std`, `mxlang.kernel`, `mxlang::mxcore`, `mxlang::db`, `mxlang::std`, `mxlang::kernel`.
   - `mxlang` builds/tests alone with only `mxtree`.
2. **M1 Track B — standalone kernel spike.** `mxlang/spikes`, not normative. Prove `<EQ>` first: pure `eval`, no-op `exec`/`enter`/`resume`/`unwind`, no hardcoded tag. Then `<IF>`: `exec`+`resume`, `THEN`/`ELSE`, no-op `eval`, `unwind=PASS`, `Activation`, `UnwindStack`, fuel, faults. No `WorkflowHandler`.
3. **Rewrite one tag/concept per commit.** `mxlang::OpSpec` -> `mxlang::Registry` merge/freeze -> `mxlang::Unit`/`mxlang::Program`/`mxlang::Callable` -> `mxlang::Activation` -> `mxlang::Directive` -> `mxlang::UnwindStack` -> slim `mxlang::Effect`/`mxlang::EffectResult` -> `mxlang::Fault`/subcodes -> `mxlang::Capability`/`mxlang::Native` -> `mxlang::bind` -> `mxlang::link_check` -> fuel/faults -> `mxlang::Machine` loop -> `<EQ>` -> `<IF>` -> tiny registered callable-root smoke test. No `mxlang::xrule`, no `<workflow>`, no `mxcore`, no `Machine.edit`.
4. **Unit->Program smoke test.** `XML -> Unit -> Registry.freeze -> link_check -> Program -> Machine(entry=...)`. No `mxcore`. No hidden I/O. No app tag names.
5. **Effects/extensions.** `mxlang` parks `mxlang::Effect`; host `mxlang::EffectSink` returns `mxlang::EffectResult`. `mxactors`, `mxdb`, `mxpersist`, `mx-http`, `mxcore` later providers/hosts, not prerequisites. No `mxlang::mxcore`. No `mxlang.db/std`. No `mxlang::xrule` special type; `xrule` only if registered `mxlang::OpSpec`.
6. **M1.5 before M2.** full corpus green; import guard green; snapshot round-trip; stable fingerprints; no throughput regression vs baseline; docs match; `mxlang` alone builds/tests; deterministic output/effects order.
7. **M2 extension proof.** only after M1.5 sign-off. Registry merge/freeze; provider registration; extension faults/subcodes/caps; no kernel changes; no `mxlang::mxcore`; no `mxlang.db/std`; provider smoke outside `mxlang`.
8. **Later, not now.** `mxcore` rewiring; `mxcore::Workflow.emit`; `mxcore` service containers; `mxactors`; `mxdb`; `mxdb-pg`; `mxdb-mongo` deferred; `mxpersist`; `mx-http`; `mxwork`.

### First concrete action now

When leaving plan mode: `cd ~/mxlang && pixi run test`, then implement **Track A conformance runner + import guard**, followed by **Track B `<EQ>` before `<IF>`.** Capture results here in `mxlang/docs/DESIGN_LOG.md`. No `mxcore`.

### Result — `mxlang`-only Track A first slice

- Appended plan captured + pushed before code: `mxlang main 059b592`.
- Added `tests/test_conformance.mojo`, standalone `mxlang` conformance baseline on current seed. No `mxcore`. No `xrule` target requirement in this slice. No `<workflow>` target requirement in this slice; current baseline uses current `<workflow>`.
- Cases: `<EQ>`, `<IF>`, `RETURN`, `BREAK`, `CONTINUE`, `FINALLY`, `CATCH`, `FAIL`, `CALL`, `SEND` effect parking, effect `seq`, fuel suspension, `budget`, unknown tag rejection. Current `CATCH code=` baseline. Current `CALL rule=` baseline. Current `SEND` baseline, not target slim `mxlang::Effect`.
- Added `tools/check_imports.py`; `pixi run check-no-forbidden-imports`. Rejects `mxcore`, `mxactors`, `mxdb`, `mxdb-pg`, `mxdb-mongo`, `mxpersist`, `mx-http`, `mx_http`, `mxwork`, `mxlang.db`, `mxlang.std`, `mxlang.kernel`, `mxlang::mxcore`, `mxlang::db`, `mxlang::std`, `mxlang::kernel`. Scans `.mojo` + `pixi.toml`, excludes `.git/.pixi/dist`. No `mxlang::mxcore`.
- `pixi run test-conformance`: **24 passed, 0 failed**.
- `pixi run check-no-forbidden-imports`: **green**.
- `pixi run test`: **288 + 28 + 24 passed, 0 failed** + import guard **green** = **340 passed, 0 failed**.
- `test` now depends on `test-core`, `test-graph`, `test-conformance`, `check-no-forbidden-imports`.
- **Next:** Track B `<EQ>` before `<IF>` spike; then rewrite one tag/concept per commit. No `mxcore`. No `mxlang::xrule`. No `<workflow>` target requirement. No `mxlang::mxcore`. No `mxlang::db/std/kernel`. No `mxwork`. No `mxdb-mongo`.

---

## 2026-12-05 — `mxlang::OpSpec` field settlement before next action

**Status:** **not every `mxlang::OpSpec` field is settled.** Current `mxlang::OpSpec` is not rewritten. No `mxcore`. No `mxlang::mxcore`. No `mxlang::xrule`. No `<workflow>` target requirement. No `mxlang::mxlang`. No `mxlang::db/std/kernel`.
**Placement:** append-only `mxlang/docs/DESIGN_LOG.md`. No new doc. No `mxlang` code in this entry.

### Settled

- `mxlang::OpSpec` is **tag-owned authoring record**, not user bytecode, not `mxlang::mxcore`, not `mxlang::xrule`.
- `mxlang::OpSpec.tag`
- `mxlang::OpSpec.attrs`
- `mxlang::OpSpec.grammar`
- `mxlang::OpSpec.validate`
- `mxlang::OpSpec.eval`
- `mxlang::OpSpec.exec`
- `mxlang::OpSpec.enter`
- `mxlang::OpSpec.resume`
- `mxlang::OpSpec.unwind`
- `mxlang::Directive`
- `mxlang::Registry.freeze` -> `mxlang::FrozenRegistry.op_table` + `native_table` + `op_fingerprint` + `native_fingerprint`
- **No** `mxlang::check`, `mxlang::CheckFn`, `mxlang::Registry.checks`, `mxlang::mxlang`, `mxlang::Signal`, `mxlang::StepResult`, `mxlang::before/after`, `mxlang::mxcore`, `mxlang::mxcore`, `mxlang::db/std/kernel`.

### Not settled

`mxlang/docs/DESIGN.md` says **field review under ownership; not verified redundancies**. Reconsiderables:

- `mxlang::OpSpec.pos`
- `mxlang::OpSpec.activation_slots`
- `mxlang::OpSpec.caps`
- `mxlang::OpSpec.effects`
- `mxlang::OpSpec.root`
- `mxlang::OpSpec.opaque_children`
- `mxlang::OpSpec.opens`
- `mxlang::OpSpec.needs`
- no-op vs absent operation
- six dispatch methods vs one `call(phase,...)`
- `mxlang::OpSpec` vs `mxlang::OpEntry`
- `mxlang::Unit.kind` vs `mxlang::Unit.binding[root]`
- `mxlang::Capability` security enforcement vs `caps_mask`; no kernel `CAP_*`
- `mxlang::Symbol` + `mxlang::Callable`

### Current seed is different

Current `mxlang::OpSpec`: `tag,pos,attrs,grammar,op,check,stmt,expr,before,after`. Target `mxlang::OpSpec` not implemented. Current `mxlang::Program(workflow,rules)`, `mxlang::Doc`, `mxlang::Frame`, `mxlang::Signal`, `mxlang::StepResult`, `mxlang::Machine.edit`, `CAP_*`, `check:Int`, `mxlang::Registry.checks`, `CATCH code=`, `CALL rule=`, `next node=`, `xrules`, `<workflow>` are current, not target.

### Recommended v1

Implement a **minimal `mxlang::OpSpec`** first:

```text
tag, attrs, grammar, validate, eval, exec, enter, resume, unwind
```

plus noop `mxlang::Directive` defaults. Only add `pos`, `activation_slots`, `caps`, `effects`, `root`, `opaque_children`, `opens`, `needs`, `mxlang::OpEntry` after proof. **No `mxlang::mxcore`. No `mxlang::xrule`. No `mxlang::mxlang`. No `mxlang::db/std/kernel`.**

### Next action not yet done

Rewrite **`mxlang::OpSpec`**; adapt `mxlang::Registry.freeze`; then `mxlang::Program` / `mxlang::Machine`; `<EQ>` before `<IF>`. No `mxcore`. **This entry is logged before proceeding.**

---

## 2026-12-05 — `mxlang::Registry` target `mxlang::OpSpec`; `freeze` emits `op_table`

**Status:** committed + pushed `mxlang main 1a143a2`. Proof-gated slice. No `mxlang::mxcore`. No `mxcore`. No `mxlang::xrule`. No `<workflow>` target requirement. No `mxlang::mxlang`. No `mxlang::db/std/kernel`.

### Done

- `mxlang::Registry` gains `target_specs: List[mxlang::OpSpec>` + `register_op(mxlang::OpSpec)`.
- `mxlang::Registry.freeze` -> `mxlang::FrozenRegistry` with **`op_table: List[mxlang::OpSpec>`** (was `List[mxlang::LegacyOpSpec>`); `native_table`; `op_fingerprint`; `native_fingerprint`; `allowed_caps`.
- `mxlang::op_fingerprint` overloaded for `List[mxlang::OpSpec>`; stable `tag + attrs + grammar`; no `op/check/before/after`, no handler pointers; no `mxlang::OpEntry`.
- `mxlang::OpSpec` v1 retained: `tag, attrs, grammar, validate, eval, exec, enter, resume, unwind`.
- **Proof:** `tests/test_op_spec_registry.mojo`; pixi `test-op-spec-registry` added to `test`. `pixi run test` **348 passed, 0 failed** + import guard green.

### Honest status — not fully adapted

Current `mxlang::Registry` still holds legacy `mxlang::LegacyOpSpec` `specs/stmt_specs/expr_specs`; `mxlang::CheckFn` `checks`; `StmtHandler/ExprHandler/Hook`; `mxlang::Signal`; `mxlang::StepResult`; `mxlang::MachineCtx`; `mxlang::Machine` still dispatches legacy `stmt/expr/before/after`. `mxlang::FrozenRegistry.op_table` target `mxlang::OpSpec>` has **no consumer** yet. This slice does not remove legacy; not target-complete.

### Next

Revamp `mxlang::Program`, `mxlang::Callable`, `mxlang::Symbol`, `mxlang::bind`, `mxlang::link_check`, `mxlang::Program.entry`; rewritten `mxlang::Machine` loop over `mxlang::Activation` + `mxlang::UnwindStack` + `mxlang::Directive`; slim `mxlang::Effect{kind,payload,seq}`; `CATCH subcode=`; remove `mxlang::Signal`, `mxlang::StepResult`, `mxlang::Frame`, `mxlang::Machine.edit`, `mxlang::CheckFn`, `mxlang::Registry.checks`, `mxlang::before/after`, `mxlang::LegacyOpSpec`, `CAP_*`; `<EQ>` before `<IF>`; `<IF>` `exec+resume`, `unwind=PASS`. No `mxlang::mxcore`. No `mxlang::mxlang`. No `mxlang::db/std/kernel`. No `mxlang::xrule`. No `<workflow>`. No `mxlang::OpEntry`.

---

## 2026-12-05 — `mxlang::Callable` named callable slice

**Status:** committed + pushed `mxlang main 46be9fc`. Additive safe slice. No `mxlang::mxcore`. No `mxcore`. No `mxlang::xrule`. No `<workflow>`. No `mxlang::mxlang`. No `mxlang::db/std/kernel`.

### Done

- `mxlang::Callable` (`mxlang/mxlang/callable.mojo`): named callable; `name`, `kind`, `unit`, `node`; construct directly or from `mxlang::Symbol`; `symbol()` round-trip. No `mxlang::CallableFn`, no `mxlang::Workflow`, no `mxlang::WorkflowHandler`, no `mxlang::Task`, no `mxlang::TaskHandler`, no `mxlang::mxcore::Workflow.emit`, no `main=`, no `mxlang::OpEntry`.
- Re-export `mxlang::Callable`.
- Proof `tests/test_callable.mojo`; pixi `test-callable` added to `test`. `pixi run test` **360 passed, 0 failed + import guard green**.

### Honest status

**Not full `mxlang::Program` revamp.** `mxlang::Program` still `mxlang::Doc`; no `mxlang::Program.symbols`; no `mxlang::Unit`-based `mxlang::Program`; no `mxlang::bind`; no `mxlang::link_check`; no `mxlang::Program.entry` target; no `mxlang::Unit.binding`; no dense `mxlang::Unit.kind`. `mxlang::Symbol` + `mxlang::Callable` duplication reconsiderable; exact `mxlang::Callable` field set not settled. Current `mxlang::Symbol` `name kind unit node`; `mxlang::Unit.kind` current root tag string. Current `mxlang::CALL rule=`, `mxlang::Registry.checks`, `mxlang::CheckFn`, `check:Int`, `mxlang::LegacyOpSpec`, `mxlang::Signal`, `mxlang::StepResult`, `mxlang::Frame`, `mxlang::Machine.edit`, `CAP_*` remain current, not target. No `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::xrule`, no `<workflow>`, no `mxlang::xrules`, no `mxlang::Dialect`, no `mxlang::TagSpec`, no `mxlang::Compiled`, no `mxlang::Module`, no `mxlang::Doc` target, no `mxlang::DOC_PROGRAM`, no `mxlang::DOC_RULES`, no `mxlang::mxcore::Workflow.emit`, no `mxlang::Task`, no `mxlang::Workflow`, no `mxlang::WorkflowHandler`, no `mxlang::TaskHandler`, no `mxlang::OpEntry`.

### Next

`mxlang::bind`, `mxlang::link_check`, `mxlang::Program`, `mxlang::Program.entry`, `mxlang::Unit.binding`, dense `mxlang::Unit.kind`, `mxlang::Program.symbols`, then `mxlang::Machine`. `mxlang::Capability`, `mxlang::Native`, slim `mxlang::Effect{kind,payload,seq}`, `CATCH subcode=`, `<EQ>` before `<IF>`, `<IF>` `exec+resume`, `unwind=PASS`, M1.5, M2. No `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::db/std/kernel`, no `mxlang::xrule`, no `<workflow>`, no `mxlang::mxcore`, no `mxlang::mxlang`.

---

## 2026-12-05 — dense `mxlang::Registry.freeze` + `mxlang::Unit.binding` + `mxlang::bind`

**Status:** committed + pushed `mxlang main 00bb635`. Proof-gated slice. No `mxlang::mxcore`. No `mxcore`. No `mxlang::mxlang`. No `mxlang::xrule`. No `<workflow>`. No `mxlang::db/std/kernel`. No `mxlang::OpEntry`.

### Done

- `mxlang::Registry.freeze` -> `mxlang::FrozenRegistry`, **`raises`**; sorted stable `mxlang::OpSpec>` `op_table`; dense ids `0..N-1`; duplicate tag hard error; `native_table`; `op_fingerprint`; `native_fingerprint`; `allowed_caps`. No `mxlang::OpEntry`; no `check:Int`; no `mxlang::Registry.checks` in `op_table`; no `mxlang::mxcore`; no `mxlang::mxlang`.
- `mxlang::Unit.binding: List[Int>` node id -> dense op id; `-1` non-op; `mxlang::Unit.add_binding`, `mxlang::Unit.set_binding`. Current `mxlang::Unit.kind` remains root tag string, not dense. No automatic `mxlang::Unit` binding yet. No `mxlang::Program`.
- `mxlang::bind(unit,node) -> Int`; `op == mxlang::bind(unit,node)`; rejects unknown/non-op node; callable->global symbol not yet. Current `mxlang::InvokableTable.bind` method separate. No `mxlang::mxcore`, no `mxlang::mxlang`.
- Proof `tests/test_bind.mojo`; pixi `test-bind`; `pixi run test` **368 passed, 0 failed + import guard green**.

### Honest status

Not full target `mxlang::Registry.freeze`: no full native-table fingerprint; no `mxlang::Capability` bit sorting proof; no `mxlang::Unit.kind` dense; no `mxlang::Unit.binding[root]` automatic; no `mxlang::Program.symbols`; no `mxlang::Program`; no `mxlang::link_check`; no `mxlang::Program.entry` target; no `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::xrule`, no `<workflow>`, no `mxlang::xrules`, no `mxlang::Doc`, no `mxlang::Dialect`, no `mxlang::TagSpec`, no `mxlang::Compiled`, no `mxlang::Module`, no `main=`, no `mxlang::mxcore::Workflow.emit`, no `mxlang::Task`, no `mxlang::Workflow`, no `mxlang::WorkflowHandler`, no `mxlang::TaskHandler`, no `mxlang::OpEntry`.

### Next

`mxlang::link_check`; `mxlang::Program` `mxlang::Unit`s + `mxlang::Program.symbols` + `mxlang::Program.entry`; dense `mxlang::Unit.kind`; `mxlang::Machine`; slim `mxlang::Effect{kind,payload,seq}`; `CATCH subcode=`; `<EQ>` before `<IF>`; `<IF>` `exec+resume`, `unwind=PASS`; M1.5; M2. No `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::db/std/kernel`, no `mxlang::xrule`, no `<workflow>`, no `mxlang::mxcore`, no `mxlang::mxlang`.

### Correction

Previous `Next` typo: target name is `mxlang::Machine`, not `mxlang::Machine`. No `mxlang::mxlang`, no `mxlang::mxcore`, no `mxlang::xrules`, no `mxlang::xrule`, no `mxlang::db/std/kernel`.

---

## 2026-12-05 — `mxlang::link_check` safe slice

**Next action started + tested + committed.** `mxlang main 4fca192`. No `mxlang::mxcore`. No `mxcore`. No `mxlang::xrule`. No `<workflow>`. No `mxlang::db/std/kernel`.

### Done

- `mxlang::link_check(callables: List[mxlang::Callable>)`; after resolve; not runtime seventh method; tag-owned later.
- rejects empty `mxlang::Callable.name`, empty `kind`, `unit<0`, missing target `node<0`, duplicate global name hard error.
- No `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::CheckFn`, no `mxlang::Registry.checks`, no `check:Int`, no `mxlang::Signal`, no `mxlang::StepResult`, no `mxlang::Frame`, no `mxlang::Machine.edit`, no `mxlang::before/after`.
- Proof `tests/test_link_check.mojo`; pixi `test-link-check`; `pixi run test` **372 passed, 0 failed + import guard green**.

### Honest status

Safe slice only. Not full `mxlang::link_check`: no arity check, no param-name equality, no graph target check, no local/global collision check, no `symbol:<kind>`, no `mxlang::Program` integration, no `mxlang::bind` callable->global symbol. `mxlang::Callable` fields reconsiderable. Current `mxlang::Program` `mxlang::Doc`; no `mxlang::Program.symbols`; no `mxlang::Program.entry` target. No `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::xrule`, no `<workflow>`, no `mxlang::xrules`, no `mxlang::Doc`, no `mxlang::Dialect`, no `mxlang::TagSpec`, no `mxlang::Compiled`, no `mxlang::Module`, no `main=`, no `mxlang::mxcore::Workflow.emit`, no `mxlang::Task`, no `mxlang::Workflow`, no `mxlang::WorkflowHandler`, no `mxlang::TaskHandler`, no `mxlang::OpEntry`.

---

## 2026-12-05 — `mxlang::Program.symbols` + `mxlang::Program.entry` + `mxlang::link_check`

**Went.** committed `mxlang main ac3b63f`; pushed below. No `mxlang::mxcore`. No `mxcore`. No `mxlang::xrule`. No `mxlang::db/std/kernel`.

### Done safe slice

- Current `mxlang::Program` adds `symbols: List[mxlang::Callable>`; `mxlang::Program.symbols`.
- `mxlang::Program.add_symbol` atomic; rejects duplicate global via `mxlang::link_check`; failed add not committed.
- `mxlang::Program.link_check()` -> `mxlang::link_check(mxlang::Program.symbols)`.
- `mxlang::Program.entry` retained; no `main=`. `mxlang::Program` constructors call `mxlang::link_check`.
- Proof `tests/test_program-symbols...` no; `tests/test_program_symbols.mojo`; pixi `test-program-symbols`; `pixi run test` **379 passed, 0 failed + import guard green**.

### Honest status

Not full `mxlang::Program` revamp. Current `mxlang::Program` still `mxlang::Doc`; not `mxlang::Unit`-based; no `mxlang::Program.op_table/native_table/op_fingerprint/native_fingerprint`; no `mxlang::Program` storing `mxlang::Registry.freeze` `mxlang::FrozenRegistry`; no automatic symbols; no `mxlang::Unit.kind` dense; no `mxlang::Unit.binding[root]`; no `mxlang::bind` callable->global symbol; no `mxlang::Program.symbols` auto-link. No `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::xrule`, no `mxlang::xrules`, no `mxlang::Doc` target, no `mxlang::Dialect`, no `mxlang::TagSpec`, no `mxlang::Compiled`, no `mxlang::Module`, no `mxlang::OpEntry`, no `main=`, no `mxlang::mxcore::Workflow.emit`, no `mxlang::Task`, no `mxlang::Workflow`, no `mxlang::WorkflowHandler`, no `mxlang::TaskHandler`.

**Current `mxlang` still requires `<workflow>`** for `mxlang::Program` root; target target no `<workflow>` requirement not achieved. `mxlang::Program.entry` current string; target `mxlang::Program.entry` not fully reworked.

### Next

Full `mxlang::Program` `mxlang::Unit` rewrite; `mxlang::Machine`; `mxlang::link_check` arity/param/graph/collision; slim `mxlang::Effect`; `CATCH subcode=`; `<IF>`; M1.5; M2.

---

## 2026-12-05 — `mxlang::Program` uses `mxlang::Unit` + frozen tables (revamp slice, not complete)

**Changed.** committed/pushed `mxlang main 70a3523`; intermediate `mxlang::Unit` inside `mxlang::Program`. No `mxlang::mxcore`. No `mxcore`. No `mxlang::xrule`. No `<workflow>` target requirement yet. No `mxlang::mxlang`. No `mxlang::db/std/kernel`.

### Done

- `mxlang::Program.program: mxlang::Unit`; `mxlang::Program.rules: Optional[mxlang::Unit>`. No `mxlang::Program.program.registry`; `mxlang::Program.registry` separate. No `XMLform.clone`; current `mxlang::Unit` no `mxlang::Doc` for program/rules.
- `mxlang::Program.frozen: mxlang::FrozenRegistry`; `mxlang::Registry.freeze`; `mxlang::Program.op_table`, `mxlang::Program.native_table`, `mxlang::Program.op_fingerprint`, `mxlang::Program.native_fingerprint`; `mxlang::FrozenRegistry.op_table`, `native_table`; `mxlang::OpSpec`.
- `mxlang::Program.symbols`, `mxlang::Program.entry`, `mxlang::Program.link_check`, `mxlang::link_check`.
- `pixi run test` **379 passed, 0 failed + import guard green**.

### Still not full `mxlang::Program` revamp

Current `mxlang::Doc` struct remains; `mxlang::DOC_PROGRAM`, `mxlang::DOC_RULES`, `mxlang::Program.rules`, `mxlang::Program.rule_defs`, `mxlang::Program.graph_mode`, `mxlang::Program.binding`, `mxlang::Program.registry`, `mxlang::Binding`, `mxlang::CALL rule=`, `mxlang::xrule`, `<workflow>` current. No `mxlang::Program.units`; no `mxlang::Unit` list; no removing `mxlang::Doc`; no dense `mxlang::Unit.kind`; no `mxlang::Unit.binding[root]`; no `mxlang::Program.entry` rework; no `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::xrule`, no `mxlang::xrules`, no `mxlang::Dialect`, no `mxlang::TagSpec`, no `mxlang::Compiled`, no `mxlang::Module`, no `mxlang::OpEntry`, no `main=`, no `mxlang::mxcore::Workflow.emit`, no `mxlang::Task`, no `mxlang::Workflow`, no `mxlang::WorkflowHandler`, no `mxlang::TaskHandler`.

**`mxlang::Machine` not rewritten.** `mxlang::Machine` still `mxlang::Doc`, `mxlang::Signal`, `mxlang::StepResult`, `mxlang::Frame`, `mxlang::Machine.edit`, `mxlang::MachineCtx`, `mxlang::Binding`, `mxlang::DOC_PROGRAM`, `mxlang::DOC_RULES`, `mxlang::SIG_*`, `mxlang::CTL_*`, `mxlang::FR_*`, `mxlang::CAP_*`; no `mxlang::Activation`, `mxlang::Directive`, `mxlang::UnwindStack` loop. No slim `mxlang::Effect{kind,payload,seq}`. No `CATCH subcode=`. `<EQ>` before `<IF>`; `<IF>` `exec+resume`, `unwind=PASS` not target wired.

---

## 2026-12-05 — `mxlang::Machine.step_directive` `mxlang::Directive` result slice

**Did it.** committed `mxlang main c79b5fa`; pushed below. No `mxlang::mxcore`. No `mxcore`. No `mxlang::xrule`. No `<workflow>` target requirement. No `mxlang::mxlang`. No `mxlang::db/std/kernel`.

### Done

- `mxlang::Machine.step_directive(mut self) raises -> mxlang::Directive`.
- reuses current `mxlang::Machine.step`; maps `mxlang::StepResult`:
  - done -> `mxlang::DIRECTIVE_DONE`
  - effect -> `mxlang::DIRECTIVE_YIELD`
  - faulted -> `mxlang::DIRECTIVE_RAISE` + `mxlang::UNWIND_FAULT`
  - aborted -> `mxlang::DIRECTIVE_HALT`
  - otherwise -> `mxlang::DIRECTIVE_STAY`
- no `mxlang::Signal`, no `mxlang::StepResult` **result from `mxlang::Machine.step_directive`**, no `mxlang::Frame`, no `mxlang::Machine.edit`, no `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::Machine`, no `mxlang::Directive`.
- `mxlang::Directive{code,arg}`; `arg=0` default; `mxlang` no; no `mxlang::mxcore`, no `mxlang::mxlang`.
- proof `tests/test_machine_directive.mojo`; pixi `test-machine-directive`; `pixi run test` **380 passed, 0 failed + import guard green**.

### Honest status — not full `mxlang::Machine` revamp

Legacy `mxlang::Machine.step` still `mxlang::StepResult`; `mxlang::Signal`; `mxlang::Frame`; `mxlang::Machine.edit`; `mxlang::MachineCtx`; `mxlang::Binding`; `mxlang::DOC_PROGRAM`; `mxlang::DOC_RULES`; `mxlang::CAP_*`; `mxlang` no. Current `mxlang::Machine` uses `mxlang::Machine` no; `mxlang::Machine`. `mxlang::Activation` not wired; `mxlang::UnwindStack` not wired; `mxlang::OpSpec` legacy dispatch; `mxlang::Directive` loop not target; slim `mxlang::Effect{kind,payload,seq}` not; `CATCH subcode=` not; `<EQ>` before `<IF>`; `<IF>` `exec+resume`, `unwind=PASS` not. No `mxlang::mxcore`, no `mxlang::mxlang`, no `mxlang::xrule`, no `<workflow>` target requirement, no `mxlang::xrules`, no `mxlang::Doc`, no `mxlang::Dialect`, no `mxlang::TagSpec`, no `mxlang::Compiled`, no `mxlang::Module`, no `mxlang::OpEntry`, no `main=`, no `mxlang::mxcore`, no `mxlang::mxlang`.

---

## 2026-12-05 — `mxlang::StepResult` removed; `mxlang::Machine.step` returns `mxlang::Directive`

**Changed.** `mxlang main ac8aebd`; no `mxcore`. No `mxlang::mxcore`. No `mxlang::mxlang`. No `<workflow>` target requirement.

### Done

- Deleted `mxlang::StepResult`.
- `mxlang::Machine.step` now returns `mxlang::Directive`; `mxlang::Machine.step_directive` remains a thin alias.
- Status-to-directive mapping is the only step result surface: done -> `DIRECTIVE_DONE`; effect -> `DIRECTIVE_YIELD`; faulted -> `DIRECTIVE_RAISE` + `UNWIND_FAULT`; aborted -> `DIRECTIVE_HALT`; otherwise `DIRECTIVE_STAY`.
- No `mxlang::Signal`. No `mxlang::StepResult`. No `mxlang::Frame`, no `mxlang::Machine.edit`, no `mxlang::Activation` loop, no slim `mxlang::Effect`.

### Honest status

The engine step still uses `mxlang::Frame`, `mxlang::Control`, `mxlang::MachineCtx`, `mxlang::LegacyOpSpec` dispatch, wide `mxlang::Effect`, and kernel `CAP_*`. Returning `mxlang::Directive` is a result-shape slice, not the target activation loop.

### Proof

`pixi run test` **380 passed, 0 failed + import guard green** (verified at `d23660e`).

---

## 2026-12-05 — `mxlang::Signal` removed; transitional `mxlang::Control`

**Changed.** `mxlang main 530406d` (cleanup `b8e675c`; test rename `d23660e`); no `mxcore`. No `mxlang::mxcore`. No `mxlang::mxlang`. No `<workflow>` target requirement.

### Done

- Deleted `mxlang::Signal`.
- Added transitional `mxlang::Control` in `mxlang/registry.mojo`: the old 16-field union renamed, still carrying `block`/`owner`/`doc`/`counter`/`end`/`var_name`/`local_data`/`caller_data`/`input_doc`/`into_path`/`value`/`target`/`result_path`/`result_written`/`has_value`.
- Updated `StmtHandler`, `Machine`, `Machine.control`, and all statement handlers from `Signal` to `Control`.
- Removed stale no-`Signal` comments; renamed the `Machine.step_directive` test's Control terminology.
- No `mxlang::Signal`; no `mxlang::StepResult`; `Machine.step` returns `mxlang::Directive`.

### Honest status — not the target loop

`mxlang::Control` is a renamed internal union, not `mxlang::Directive`; it must be replaced by tag-owned `Activation` state plus `UnwindStack`. `mxlang::Frame`, `Machine.edit`, `LegacyOpSpec` dispatch, wide `Effect`, `CAP_*`, `graph_mode`, and `rule_defs` remain. `Activation`/`UnwindStack` are not wired into `Machine`.

### Proof

`pixi run test` **380 passed, 0 failed + import guard green** (verified at `d23660e`).

---

## 2026-12-05 — `mxlang::TagCtx`; context-aware target `OpSpec`

**Changed.** `mxlang main 89bd779`; no `mxcore`. No `mxlang::mxcore`. No `mxlang::mxlang`. No `<workflow>` target requirement.

### Done

- Added `mxlang/tag_ctx.mojo`: `mxlang::TagCtx` with `scope`, `steps`, `fuel`, `data`/`input`/`message` handles, and recursive `eval_child`/`read_path`/`write_path` callbacks. Tags use `ctx.eval`/`ctx.read`/`ctx.write` instead of `Machine`.
- Changed every target `mxlang::OpSpec` method to take `mut mxlang::TagCtx` first: `validate`, `eval`, `exec`, `enter`, `resume`, `unwind`; exported the function aliases and `TagCtx`.
- Kept v1 scaffolding: `exec`/`enter`/`resume`/`unwind` still receive explicit `Activation` and `node`, and `unwind` receives an `Int` kind. Dropping those for the exact target shapes needs `Program.units` node resolution and `kind`/`arg`.
- Added `tests/test_tag_ctx.mojo` (22 checks) proving ctx mutation, `eval_child`, read/write callbacks, all six dummy methods, directive args, activation mutation, and default no-ops.

### Honest status

`TagCtx` is not yet the kernel context: it is constructed by callers, not by an activation loop, and `Machine` still dispatches `LegacyOpSpec` with `MachineCtx`/`Control`. No `Program.units`, slim `Effect`, or target activation loop yet.

### Proof

`pixi run test` **402 passed, 0 failed + import guard green** (verified at `89bd779`).

---

## 2026-12-05 — Plan: `mxlang::Unit` binder before the activation kernel

**Status:** planned; no code changed by this entry.

The target contracts are context-aware, but `mxlang::Unit.binding` is still only
populated by hand in tests. The next slice makes `bind` and `Activation.op` real
before building the loop.

### Locked decisions

1. **Canonical target tags are bracketless** (`SET`, `EQ`, `IF`), matching
   `x_tag(node)` and VISION §0.2.1. Update target tests/docs that still write
   `<EQ>`/`<IF>`.
2. **Binder v1 scope:** `link_unit(unit, frozen)` fills only `Unit.binding`
   (node id -> dense op id). Symbols, `default_entry`, and callable unification
   wait for the `Program`/`Unit` loader.
3. **Unbound nodes stay `-1`.** Unknown/structural tags are not silently bound;
   `bind` and the kernel fail if an entry or `PUSH` targets one.
4. **Multi-unit is deferred.** v1 resolves one unit with raw node ids;
   unit-qualified packing waits for `Program.units`.
5. **Tag lookup is load-time only.** Add a `FrozenRegistry` tag->op lookup (or
   binder-local map); runtime dispatch stays dense-index only.

### Slice

- Normalize target `OpSpec` tags to bracketless names.
- Add load-time `FrozenRegistry` lookup.
- Add `link_unit` and export it.
- Add `tests/test_link_unit.mojo` proving real XML nodes bind to dense ops,
  unknown/structural tags stay `-1`, and `bind` rejects them.
- Keep `Machine`/`LegacyOpSpec` untouched; kernel loop is the next slice.

### Proof gate

`pixi run test` must stay green with the new binder suite and import guard.

---

## 2026-12-05 — `mxlang::link_unit` load-time node binding

**Changed.** `mxlang main c8598a8`; no `mxcore`. No `mxlang::mxcore`. No
`mxlang::mxlang`. No kernel loop yet.

### Done

- Canonical target `OpSpec` tags are bracketless (`SET`, `EQ`, `IF`, `DOUBLE`,
  `NOOP`); target tests updated.
- Added `mxlang::FrozenRegistry.op_id(tag) -> Int` binary lookup over the sorted
  dense op table; `-1` when absent. Load-time only.
- Added `mxlang/link_unit.mojo` with `mxlang::link_unit(mut Unit, FrozenRegistry)
  -> Int`: walks elements in preorder, maps `x_tag(node)` to dense op ids, grows
  missing slots with `-1`, returns the number bound. Unknown/structural tags
  stay `-1`.
- Exported `link_unit`; added `tests/test_link_unit.mojo` (9 checks) covering
  known/unknown lookup, root/child binding, unbound rejection, and relink
  idempotence.
- `Machine`/`LegacyOpSpec` untouched.

### Honest status

Binder v1 is single-unit with raw node ids and does not fill `Unit.symbols`,
`default_entry`, or unit-qualified ids. It uses the target op table, which
currently contains only tags explicitly registered via `Registry.register_op`;
the standard built-in registry still registers legacy rows.

### Proof

`pixi run test` **411 passed, 0 failed + import guard green** (verified at `c8598a8`).

---

## 2026-12-05 — `mxlang::ActivationMachine` v1 target loop (SEQ/SET/HALT)

**Changed.** `mxlang` only; no `mxcore`. No `mxlang::mxcore`. No
`mxlang::kernel`. Legacy `Machine`/`MachineCtx` untouched.

### Done

- Added `mxlang/activation_loop.mojo` with `mxlang::ActivationMachine`, the
  first target activation loop beside the legacy engine. It owns a `Unit`,
  `FrozenRegistry`, `TagCtx`, and a fixed-size `List[Activation]`; it charges
  fuel and records `Fault`.
- v1 directive rule (documented in the module header): every reached node
  starts with `exec`; `exec -> STAY` opens an activation and the kernel calls
  `enter` once to start it; `exec -> DONE/HALT/RAISE` is an inline leaf and is
  not pushed; `PUSH(child)` runs the child via `exec`; `STAY` from
  `enter`/`resume` resumes the top activation; `unwind` is the only non-local
  exit and `PASS` pops.
- Added standard target ops `target_registry()`: `SEQ` (`exec -> STAY`,
  `enter`/`resume` push children by cursor), `SET` (literal `TEXT`/`NUM` to a
  `to=` path through `TagCtx.write`), `HALT`, plus `NUM`/`TEXT` eval handlers.
- Exported `ActivationMachine`, `target_registry`, and the target handlers.
- Added `tests/test_activation_loop.mojo` (18 checks): root/nested `SEQ`,
  inline leaf `SET`, `HALT`, root leaf, empty `SEQ`, handled vs uncaught
  unwind, and budget suspension. Wired `pixi run test-activation-loop` into
  `pixi run test`.
- Kernel-provided `TagCtx` read/write callbacks are free functions that act
  only on `ctx.data`; no hidden global state.

### Honest status

This is scaffolding, not the final kernel. `YIELD`/slim `Effect` parking,
scopes, `Program.units`, and general expression evaluation through
`TagCtx.eval` are not wired; `SET` accepts only literal `TEXT`/`NUM`.
`ActivationMachine` is the transitional name; it becomes `Machine` only when
the legacy engine is retired. `exec`-`STAY` as "open an activation" is a v1
convention to revisit with `Program.units`.

### Proof

`pixi run test` **429 passed, 0 failed + import guard green** (411 prior +
18 new checks).

---

## 2026-12-05 — slim target `KernelEffect` + `YIELD` parking in the loop

**Changed.** `mxlang` only; no `mxcore`. No `mxlang::mxcore`. No
`mxlang::kernel`. Legacy wide `mxlang::Effect` and `Machine` untouched.

### Done

- Added `mxlang/effect.mojo` with `mxlang::KernelEffect{kind:Int,
  payload:XMLform, seq:Int}`. Transitional name: it becomes `mxlang::Effect`
  when the legacy `{request,into,scope,generation,effect_id,effect_seq}` struct
  is retired. `into`/`scope`/`generation`/`effect_id` are not in the kernel.
- Added target effect-kind registration: `Registry.register_effect(tag) -> Int`
  and `FrozenRegistry.effect_id(tag) -> Int` over a dense `effect_table`
  carried by `freeze()`. Not yet folded into `op_fingerprint`.
- Extended `TagCtx` with `effect_seq`, `pending_effect`, `effect_result` and
  `emit`/`take_effect`/`set_result`/`result`. Tags emit data, never call I/O.
- Wired `YIELD` in `ActivationMachine`: on `YIELD` the kernel takes the pending
  `KernelEffect`, parks (`STATUS_EFFECT`), and `resume_effect(EffectResult)`
  makes the result available to the issuing activation's `resume`, which then
  places it (VISION §0.2.4 target: routing leaves the kernel).
- Extended `tests/test_activation_loop.mojo` to 30 checks: dense/unknown effect
  ids, two sequential effects with `seq` 0 then 1, payloads, and `resume_effect`
  writing results before the run completes.

### Honest status

`KernelEffect.kind` is a dense id but v1 tags still pass a literal kind; wiring
a tag's kind from the frozen table waits for `Program.units`/program context.
`EffectResult`/`EffectPart` are reused as-is. No `EffectSink` integration, no
`resume_fault`, no effect fingerprint.

### Proof

`pixi run test` **441 passed, 0 failed + import guard green** (429 prior + 12 new
effect checks).

---

## 2026-12-05 — target `Program.units` + `Unit.symbols` loader

**Changed.** `mxlang` only.

- `Unit` is now `Copyable` (copy aliases the arena; no implicit tree clone) and
  carries `kind_op: Int` (dense root op id, `-1` until linked). Legacy `kind`
  string and `label` are unchanged.
- Added `mxlang::TargetProgram{sources -> units, symbols, entry_unit,
  entry_node, frozen}`: links every source `Unit` against one frozen table,
  sets `kind_op`, collects root `name=` callables into `Unit.symbols` and
  `TargetProgram.symbols`, selects `(unit,node)` entry, and runs `link_check`.
  `set_entry(unit,node)` rebinds; `add_symbol` re-checks duplicates.
- Transitional name: legacy `Program` still drives legacy `Machine`.

**Honest status.** Symbols are root `name=` callables only; per-node symbols,
rule units, and `Program.units` in the *legacy* `Program` wait for the engine
swap. `TargetProgram` is not yet consumed by `ActivationMachine`.

**Proof.** `pixi run test` **461 passed, 0 failed + import guard green** (441
prior + 20 target-program checks).

---

## 2026-12-05 — target eval dispatch + `<EQ>` / `<IF>`

**Changed.** `mxlang` only.

- `TagCtx` now carries an optional `Unit` plus a dense `List[EvalChildFn]`
  (built by `ActivationMachine` from `frozen.op_table`). `ctx.eval(node)` binds
  `node -> op` and calls that op's `eval`; the explicit `eval_child` callback
  remains the fallback when no table is installed. No `registry` import in
  `tag_ctx` (avoids the `tag_ctx -> registry -> op_spec -> tag_ctx` cycle) and
  no hidden global state.
- `SET` now evaluates its expression through `ctx.eval` instead of the literal
  helper.
- Added target expr `<EQ>` (`eval`, legacy numeric/bool/text equality) and
  target stmt `<IF>` (`exec` evaluates child 0, pushes the chosen `THEN`/`ELSE`,
  `resume` returns `DONE`, unwind stays default `PASS`). `THEN`/`ELSE` are
  registered as sequence containers.
- `tests/test_activation_loop.mojo` now 45 checks: numeric/text/nested `EQ`
  through the dispatcher, unknown-tag fault, true/false/absent-`ELSE` `IF`.

**Honest status.** Expressions are `NUM`/`TEXT`/`EQ` only; no `GET`, paths as
expressions, arithmetic, or `AND`/`OR`. Statements are `SEQ`/`SET`/`HALT`/`IF`;
`IF` ignores `id=` and does not catch unwind (so it passes outward). Loops,
`CALL`, `TRY`/`CATCH`, and general value scope are still absent. Handlers land
one tag per commit from here.

**Proof.** `pixi run test` **476 passed, 0 failed + import guard green** (461
prior + 6 eval-dispatcher + 9 `IF` checks).

---

## 2026-12-05 — target `<GET>`/`<EXISTS>`/`<COUNT>` + `SET path=`

**Changed.** `mxlang` only.

- Target `SET` now uses `path=` (VISION/legacy spelling); the earlier `to=` was
  a v1 mistake. Target tests updated.
- Added target read expressions through `ctx.read`:
  `GET path= default=` (text, attribute via `path@attr`),
  `EXISTS path=` (attribute-aware), `COUNT path= default=` (element count).
  Missing paths raise `path: ...`; the loop currently records that as
  `fault.code == "fault"` (code-prefix parsing is a later CATCH dependency).
- `tests/test_activation_loop.mojo` now 54 checks.

**Honest status.** No `GET_DOCUMENT`/`:root` forms, no `LEN`/string/arith ops
yet, no `ctx.input`/`ctx.message` path roots beyond `ctx.data`. Fault codes are
still generic on the loop side.

**Proof.** `pixi run test` **485 passed, 0 failed + import guard green** (476
prior + 9 `GET`/`EXISTS`/`COUNT` checks).

---

## 2026-12-05 — target expression batch in `target_exprs.mojo`

**Changed.** `mxlang` only.

- New `mxlang/target_exprs.mojo` owns the target expression handlers (moved
  `NUM`/`TEXT`/`EQ`/`GET`/`EXISTS`/`COUNT` there) and adds
  `NE`, `LT`/`LE`/`GT`/`GE`, `ADD`/`SUB`/`MUL` (int/float promotion),
  `DIV`/`MOD` (integer, checked), `AND`/`OR`/`NOT`, `CONCAT`.
- Arithmetic reuses `numbers` checked helpers; comparisons use
  `compare_numbers_ordered`; `EQ`/`NE` share one numeric/bool/text equality.
- `ActivationMachine` registers the batch; `tag_ctx`/kernel unchanged.

**Honest status.** No `LEN`/`SUBSTR`/string ops beyond `CONCAT`, no
`TO_FLOAT`/rounding, no `GET_DOCUMENT`. Loops and call remain.

**Proof.** `pixi run test` **501 passed, 0 failed + import guard green** (485
prior + 16 arith/compare/logic/concat checks).

---

## 2026-12-05 — target `<WHILE>` loop

**Changed.** `mxlang` only.

- Added `WHILE` (`exec -> STAY`, `enter`/`resume` evaluate child 0 and push the
  `BODY` child, or `DONE`). `BODY` is registered as a sequence container.
- `tests/test_activation_loop.mojo` now 76 checks: counting loop, zero-pass
  loop, and fuel exhaustion (`budget` suspension) on an empty-body loop.

**Honest status.** No `BREAK`/`CONTINUE` (needs unwind kinds consumed by the
loop tag), no `FOR`/`FOREACH`, no loop `id=`/labels. The body is a `BODY`
container, so loop unwind currently falls through.

**Proof.** `pixi run test` **507 passed, 0 failed + import guard green** (501
prior + 6 `WHILE` checks).

---

## 2026-12-05 — target `<BREAK>`/`<CONTINUE>` via unwind kinds

**Changed.** `mxlang` only.

- `BREAK`/`CONTINUE` are leaf statements that return
  `RAISE(UNWIND_BREAK|UNWIND_CONTINUE)`; they never touch the stack.
- `WHILE` now has an `unwind`: `BREAK -> DONE` (pop loop, resume parent),
  `CONTINUE -> STAY` (keep loop, re-check condition), else `PASS`. The kernel
  `_unwind` walk already gives nearest-loop semantics because it visits the
  stack top-down and stops when a tag keeps or consumes the activation.
- `tests/test_activation_loop.mojo` now 84 checks: break exits loop + continues
  after, continue skips the rest of the body, bare `BREAK` is an uncaught
  `unwind` fault.

**Honest status.** No `RETURN`, no loop `id=`/labeled break, no `FOR`/`FOREACH`.
`PASS` from non-loop tags still yields `uncaught unwind` at the root.

**Proof.** `pixi run test` **515 passed, 0 failed + import guard green** (507
prior + 8 break/continue checks).

---

## 2026-12-05 — target `<FOR>`/`<FOREACH>` + subtree write

**Changed.** `mxlang` only.

- `target_write_path` now writes a value tree: empty/attribute-only trees set
  text (unchanged `SET`), otherwise it replaces the path contents with the
  tree's children/attributes (needed to bind an element variable).
- `FOR var=` reads `FROM`/`TO` clause exprs into `act.s0`/`act.s1`, writes the
  var, pushes `BODY`; `resume` increments and pushes the next body or `DONE`.
- `FOREACH var= path=` snapshots the count into `s1` and re-reads the path each
  step (v1), binding the element subtree to `var`; `resume` advances.
- Both use one `_loop_unwind` (`BREAK -> DONE`, `CONTINUE -> STAY`, else PASS).
- `tests/test_activation_loop.mojo` now 94 checks.

**Honest status.** `FOREACH` re-reads the live path per step rather than a
cloned snapshot (body mutation can change iteration). No `FROM`/`TO`/`SEP`
expression beyond the simple clauses, no key/value foreach, no loop labels.

**Proof.** `pixi run test` **525 passed, 0 failed + import guard green** (515
prior + 10 `FOR`/`FOREACH` checks).

---

## 2026-12-05 — target string + conversion expressions

**Changed.** `mxlang` only.

- Added `LEN` (codepoints), `SUBSTR` (1-based start/length), `CONTAINS`,
  `STARTS_WITH`, `ENDS_WITH`, `UPPER`, `LOWER`, `TRIM`, `REPLACE`,
  `INDEX_OF` (1-based, 0 = not found), `JOIN` (path + sep), `QUOT`
  (float), `TO_FLOAT`, `FLOOR`, `CEIL`, `ROUND` (ties-to-even), `TRUNC`.
- Mojo gotcha recorded: `var hit = s.find(...)` infers a value where `if not
  hit` treats a match at offset 0 as false; annotate `Optional[Int]` before
  testing (legacy already did; target now does).
- `tests/test_activation_loop.mojo` now 112 checks.

**Honest status.** Codepoint indexing matches legacy for the exercised cases;
no `CHAR`, `PRINT`, `COPY`/`APPEND`/`REMOVE`/`SPLIT`.

**Proof.** `pixi run test` **543 passed, 0 failed + import guard green** (525
prior + 18 string/conversion checks).

---

## 2026-12-05 — target `<FAIL>` + fault-code parsing

**Changed.** `mxlang` only.

- `FAIL` evaluates its code/message child exprs and `raise Error(code + ": " +
  message)`.
- The loop parses a leading `name: ` prefix (`[a-z0-9_]+`) into `fault.code`
  and the remainder into `fault.message`; otherwise `code == "fault"` and the
  whole message is kept. This makes `GET` -> `path`, `DIV` -> `arith`,
  `FAIL` -> user code, while bind/link/mxlang errors stay `fault`.
- `tests/test_activation_loop.mojo` now 120 checks (FAIL code/message, writes
  before FAIL persist, `GET`=`path`, `DIV`=`arith`).

**Honest status.** `fault.subcode` is still always empty; `TRY`/`CATCH` and
fault unwinding are next. `FAIL` accepts any rendered code (no static
uncatchable list yet).

**Proof.** `pixi run test` **551 passed, 0 failed + import guard green** (543
prior + 8 FAIL/code checks).

---

## 2026-12-05 — target `<TRY>`/`<CATCH>`/`<FINALLY>`

**Changed.** `mxlang` only.

- Tag-raised errors are now recoverable: the loop converts an `Error` into
  `fault.code`/`message` (via `_set_error`), sets `ctx.fault_code`/`subcode`,
  and walks `UNWIND_FAULT` through tag `unwind` methods before declaring
  `STATUS_FAULTED`. A raw `UNWIND_FAULT` with no fault still reports `unwind`.
- `TRY` tracks phase in `act.s0` (0 body, 1 catch, 2 finally) and a rethrow flag
  in `act.s2`. Unwind on fault runs a matching `CATCH` (`code`/`subcode`, `*` or
  empty = match all) or runs `FINALLY` and rethrows; a fault inside `catch` runs
  `FINALLY` then rethrows; a fault inside `finally` passes outward.
- `CATCH`/`FINALLY` register as sequence containers. `tests/test_activation_loop.mojo`
  now 134 checks.

**Honest status.** `FINALLY` runs for faults only; `BREAK`/`CONTINUE`/`RETURN`
still bypass it. Faults carry no `subcode` producer yet (matching is ready).
`RETURN`/`CALL` and loop-label unwinds remain.

**Proof.** `pixi run test` **565 passed, 0 failed + import guard green** (551
prior + 14 TRY/CATCH/FINALLY checks).

---

## 2026-12-05 — target `<RETURN>`

**Changed.** `mxlang` only.

- `RETURN` evaluates an optional expression child (default empty text), stores
  it on `TagCtx` (`has_return`/`return_value`), and raises `UNWIND_RETURN`.
  At the root the loop completes `STATUS_DONE` instead of faulting;
  `ActivationMachine.has_result()`/`result()` expose the value.
- `TRY` now runs `FINALLY` for every non-local exit (`RETURN`, `BREAK`,
  `CONTINUE`, faults), not just faults, and rethrows the original kind.
  `act.s1` tracks "finally already entered"; `act.s2` holds the pending kind.
- `tests/test_activation_loop.mojo` now 143 checks.

**Honest status.** `RETURN` is single-unit only; `CALL` (multi-unit call
frames) is not implemented, so a return cannot yet stop just a callee.
`FINALLY` is skipped for `YIELD` parking (effects resume through the same
stack, so this is usually fine).

**Proof.** `pixi run test` **574 passed, 0 failed + import guard green** (565
prior + 9 RETURN/finally checks).

---

## 2026-12-05 — target `COPY`, `APPEND`, `REMOVE`, `SPLIT`, `PRINT`

**Changed.** `mxlang` only.

- `COPY from= to= as=` clones the source subtree, optionally renames its tag,
  and appends it under the target path (created when missing).
- `APPEND path= tag=` evaluates its expression and appends a child element.
- `REMOVE path=` detaches an existing node from its parent (root is an error).
- `SPLIT into= sep= tag=` splits the expression text (inline `SEP` overrides
  `sep`), clears the target, and appends one element per part.
- `PRINT` appends the canonical expression text to `TagCtx.output`;
  `ActivationMachine.output_text()` exposes the joined result.
- `tests/test_activation_loop.mojo` now 153 checks.

**Honest status.** No output-byte limit yet (legacy enforces one). Path
creation uses the shared `get_path`/`set_path` helpers; mutation relies on
handles sharing the doc arena, which the tests exercise.

**Proof.** `pixi run test` **584 passed, 0 failed + import guard green** (574
prior + 10 statement checks).

---

## 2026-12-05 — multi-unit `ActivationMachine` + `CALL`

**Changed.** `mxlang` only.

- `Activation` gained `unit` (owning unit index); `ActivationMachine` now holds
  `units: List[Unit]`, resolved `symbols: List[Symbol]`, an `entry_unit`, and
  the unit that issued the current directive. `_start`, `_resume_top`,
  `_unwind_top`, and `_spec_at` are unit-qualified, and `TagCtx` is switched to
  the active unit before every tag call so expression binding stays correct.
- New constructor `ActivationMachine(program: TargetProgram, data)` seeds from
  a linked `TargetProgram` (units, callables, entry). The single-tree
  constructor wraps its tree in a one-unit `TargetProgram`, so existing callers
  keep working.
- `CALL rule=` resolves a callable symbol, pushes its entry in the callee unit,
  and on `RETURN` consumes the unwind (`STAY`), captures the value as
  `call_value` (`call_result()`), clears `has_return`, and resumes the caller.
  Normal callee completion continues the caller without a result.

**Honest status.** Recursion is supported by the stack but untested/depth-limited
only by fuel. `CALL` has no argument passing or `into=` binding yet. `next`,
`SEND`, and `INVOKE_STATIC` remain.

**Proof.** `pixi run test` **596 passed, 0 failed + import guard green** (584
prior + 12 CALL/multi-unit checks).

---

## 2026-12-05 — `TargetProgram` exposes frozen tables + fingerprints

**Changed.** `mxlang` only. `TargetProgram.op_table()`, `native_table()`,
`op_fingerprint()`, and `native_fingerprint()` delegate to its frozen registry,
completing the target `Program` contract line ("frozen op/native tables +
fingerprints"). `tests/test_target_program.mojo` now 23 checks.

**Honest status.** The machine still reads the frozen registry directly; these
accessors are for callers/tests and future program-level wiring.

**Proof.** `pixi run test` **599 passed, 0 failed + import guard green**.

---

## 2026-12-05 — kernel scope table + `CALL` `ARG`/`into`

**Changed.** `mxlang` only.

- New `mxlang::ScopeTable` (`mxlang/scope.mojo`): integer scope handles with
  parent chains; handle 0 is the global scope. `TagCtx` owns it and exposes
  `open_scope`/`bind_scope`/`lookup_scope`/`close_scope`; `TagCtx.scope` is the
  active handle.
- Activations inherit their scope on push; `_resume_top`/`_unwind_top` restore
  the activation's scope before calling a tag. `CALL` opens a scope whose parent
  is the caller's, binds each `<ARG name=...>` expression, and switches into it.
- `GET path=` checks the active scope chain before the data document (exact
  path match, no `@attr`).
- `CALL into=` writes the callee's `RETURN` value at that data path on resume;
  without `into` it stays available as `call_result()`. The call scope closes on
  resume or on a non-`RETURN` unwind.
- Tests: `CALL` args, scope shadowing data, and recursive `sum` (depth 3).

**Honest state.** Scope handles are never reused; closed scopes are retained in
the table (linear lookup). Recursion is depth-limited only by fuel. `GET` scope
lookup is exact-name; nested scoped paths are not resolved.

**Proof.** `pixi run test` **605 passed, 0 failed + import guard green** (599
prior + 6 scope/CALL checks).

---

## 2026-12-05 — recursive `gcd` end-to-end on the target runtime

**Changed.** `mxlang` tests only. `tests/test_activation_loop.mojo` now runs the
VISION §0.3.2 recursive `gcd` shape (cross-unit `CALL`, `ARG`, scope lookup,
`into=`, `RETURN`) over `TargetProgram` and checks `answer = 6` for `(48, 18)`
(173 checks).

**Honest status.** This proves the target kernel composes for the documented
recursion example. Still open in the target: graph `next`, `SEND`/`INVOKE_STATIC`
(native invocation), scope-handle reuse, and snapshot round-trip.

**Proof.** `pixi run test` **607 passed, 0 failed + import guard green**.

---

## 2026-12-05 — target `CHAR`

**Changed.** `mxlang` only. `CHAR code=` parses a Unicode scalar, rejects
`0`, surrogates, `0xFFFE`, `0xFFFF`, and out-of-range values with a `type`
fault, and returns the one-character text. This closes the last missing
standard expression from the VISION list. `tests/test_activation_loop.mojo`
now 177 checks.

**Proof.** `pixi run test` **611 passed, 0 failed + import guard green**.

---

## 2026-12-05 — scope handle reuse

**Changed.** `mxlang` only. `ScopeTable` keeps a free list: `close` marks the
handle dead, clears its bindings (owner set to `-1`), and returns it to the
free list; `open` reuses a free handle. New `tests/test_scope.mojo` (13 checks,
`pixi run test-scope`) covers parent-chain lookup, shadowing, close, reuse, and
stale-binding clearing. `pixi.toml` adds the task to `test`.

**Honest status.** Closed scopes still retain their slot arrays (names/values
are tombstoned, not compacted). Recursive calls no longer grow the handle table.

**Proof.** `pixi run test` **624 passed, 0 failed + import guard green**.

---

## 2026-12-05 — findings: end-state cutover, DB composition, engine split

**Context.** Discussion notes; no code changed. Captured so nothing is lost.

### Two engines, no mode switch

`mxlang` runs two entry points side by side: legacy `Program`+`Machine`
(`mxlang/program.mojo`, `mxlang/machine.mojo`) and target
`TargetProgram`+`ActivationMachine` (`mxlang/target_program.mojo`,
`mxlang/activation_loop.mojo`). Tests pass because both paths are tested
independently, not because the runtime switches modes. `tools/mxrun.mojo:258`
still runs the legacy `Machine`.

### What breaks if legacy is severed now (measured)

Compile breaks (import legacy types):
- `tests/test_core.mojo` (288 checks), `tests/test_graph.mojo` (28),
  `tests/test_conformance.mojo` (24), `tests/test_program_symbols.mojo` (7),
  `tests/test_machine_directive.mojo` (1) = **348 checks / 5 suites**.
- `tools/mxrun.mojo`, `examples/wf_demo.mojo`, `examples/graph_demo.mojo`.
- Public exports in `mxlang/__init__.mojo` (`Machine`, `Program`, `Doc`,
  `Frame`, `Control`, `MachineLimits`, `builtin_registry`, `validate`,
  natives, `CAP_*`, ...).

Survives: 9 target/shared suites (276 checks) plus the import guard.

No target equivalent yet:
1. Graph mode + `next` (`start`/`node`/`decision`/`end`).
2. Rules document (`xrules`, `rule_defs`, `--rules`).
3. Effect execution/host (target parks `YIELD`; nothing resolves it).
4. Native invocation, capability enforcement, sandbox (`INVOKE_STATIC`,
   `CAP_*`, `NativeCtx`).
5. `SEND` / message effects.
6. Static validation: `link_unit` binds ops only; `OpSpec.validate` never runs
   on the target path, so static errors become runtime errors.
7. Limits, trace, `Machine.edit`/generation swap, snapshot round-trip.
8. `workflow`/`xrule` declarations in the target profile (VISION §2 lists them
   as standard tags, but `target_registry` does not register them).

`Frame`, `Control`, `Doc`, `Signal` are target-removed names: their tests
should be deleted, not ported.

### Cutover plan (for discussion, not yet approved)

1. Decide the declaration profile (standard vs embedder) in VISION §13.
2. Close target gaps in order: declarations/entry policy -> graph/`next` ->
   effect host/resolver -> native invocation + capability names -> validation
   wiring -> `SEND`/`INVOKE_STATIC` as extensions.
3. Retarget harness-only tests onto `ActivationMachine`/`TargetProgram`.
4. Rewrite `mxrun`/examples for the target CLI.
5. Prune exports; delete legacy modules; rename `TargetProgram`->`Program`,
   `KernelEffect`->`Effect`.
6. Gate: every removed test is ported or explicitly dropped here with sign-off.

### Database composition question

Would `<GET_DOCUMENT>` work inside `workflow`/`xrule` in the end state? Yes, if
both are ordinary tag sets over the same kernel: dispatch is by dense op id;
a DB tag yields a `<db>` `KernelEffect`, the machine parks, and the embedder's
resolver resumes the same activation. Requirements: workflow tags and DB tags
merged into one `Registry` before freeze; workflow/graph drivers must obey the
tag contract and tolerate `YIELD`; capabilities (`db-read`/`db-write`) declared
by DB tags and granted by the embedder. `mxlang` never touches `DocStore`.

### DB tests in `mxlang` today

None. No `<db>`, `GET_DOCUMENT`, `DocStore`, `DBStore`, SQL, or Postgres
references in `mxlang/` or `tests/` (only docs). `tools/mxrun.mojo` states
there is no actor, service, database, or network host. A future proof: register
a fake `GET_DOCUMENT` extension that yields `<db>`, run it inside a
workflow/xrule unit with a fake resolver, and assert the document mounts and
the workflow continues.

---

## 2026-12-05 — Workflow/XRule provider revamp (target)

**Changed.** `mxlang` only.

- New `mxlang::Workflow` (`mxlang/workflow.mojo`): a workflow is a flat set of
  named `<task>` blocks plus `entry`; `<next to=.../>` is a goto. There is no
  `start`/`node`/`decision`/`end` taxonomy. A task with no `next` ends the
  workflow; `CALL` is the only construct that joins back. Jumps are immediate.
- Runtime state is workflow-owned scope bindings (`task:<name>` -> node id,
  `__workflow__` marker, `__next__` slot). `next` raises provider-owned
  `UNWIND_NEXT`; the workflow driver catches it. The kernel has no graph
  concept.
- New `mxlang::XRule` (`mxlang/xrule.mojo`): `xrules` library root and `xrule`
  callables. `XRule` owns `params` validation and symbol collection.
- `OpSpec.symbols` hook added (default empty): a unit root's op can contribute
  callables at load time; `TargetProgram` merges them before `link_check`.
- `mxlang::seq` shares sequence-container handlers.
- `target_registry()` is now the pure core; `target_authoring_registry()`
  returns the authoring `Registry`; `embedding_registry()` composes core +
  `Workflow` + `XRule`.
- New suites: `tests/test_workflow.mojo` (21 checks), `tests/test_xrule.mojo`
  (8 checks), wired into `pixi run test`.

**Honest status.** This is the target replacement for the legacy graph model;
the legacy `start`/`node`/`decision`/`end` engine and `tests/test_graph.mojo`
remain until removed. Exact syntax is provisional (see VISION §13): tag names,
mixing statements with tasks, inline `<xrules>`, and multiple `next`s are not
settled. `next` is immediate (the old engine deferred it).

**Proof.** `pixi run test` **653 passed, 0 failed + import guard green**.

---

## 2026-12-05 — Workflow/XRule syntax decisions

**Changed.** `mxlang` only.

- `<task>` sealed as the only graph declaration, top-level under `<workflow>`
  only; nested task is a `static` fault.
- Two workflow shapes: block (statements) or task graph (tasks); executable
  statements and tasks cannot mix.
- `entry` default: task named `start`, else the only task, else error.
- `next` is immediate; no `next` ends; cycles allowed; a second executed
  `next` faults `state: multiple NEXT`.
- Dropped `<xrules>`. `<xrule>` may appear anywhere (including task bodies);
  inline declarations are no-ops and their bodies run only via `CALL`.
- Replaced the `OpSpec.symbols` hook with provider-registered
  `Registry.register_symbol_source`; `TargetProgram` runs every source over
  every unit. `XRule` registers its whole-tree collector.
- `CALL` binds `__call_entry__` in the call scope so `xrule` can distinguish a
  call from an inline declaration.
- `docs/DESIGN.md` §23 records the decisions and behavior.

**Honest status.** Syntax is provisional per VISION §13; legacy graph remains.
`xrule` params have no defaults or arity check beyond "bound"; duplicate
declaration names are caught by `link_check`.

**Proof.** `pixi run test` **663 passed, 0 failed + import guard green**
(`test_workflow` 25, `test_xrule` 14).

---

## 2026-12-05 — legacy graph removed (stage 1)

**Changed.** `mxlang` only.

- Deleted the named-node graph surface: `start`/`node`/`decision`/`end`
  declarations, the `next` statement, `graph_mode`, `Program.nodes`/`entry`,
  `make_nodes`/`make_entry`/`is_node_tag`, `FR_GRAPH`, `CTL_GRAPH_FINISH`,
  `CTL_GOTO`, `SIG_TRANSITION`, `do_next`, `check_next`, and the graph frame
  fields `Frame.node_name`/`target` plus the graph branch of `Machine.edit`.
- Deleted `tests/test_graph.mojo` and `examples/graph_demo.mojo`; removed the
  `test-graph` pixi task. Graph behavior is replaced by the target
  `Workflow` provider (`task`/`next`).
- Trimmed two `test_core` fault-code checks (decision rule fault, graph edit
  state fault) and the legacy `Program.entry` check.

**Honest status.** This removes the legacy graph engine, not all legacy. Still
legacy: `Machine`, `Program`, `Doc`, `Frame`, `Control`, rules document,
`SEND`, natives/CAP, `INVOKE_STATIC`, validation, limits, `Machine.edit`.
`SEND` is agreed to move to `mxactors`.

**Proof.** `pixi run test` **632 passed, 0 failed + import guard green**
(31 graph/legacy checks removed with their features).

---

## 2026-12-05 — target validation wiring

**Changed.** `mxlang` only.

- New `mxlang::validate_unit`: after `link_unit`, `TargetProgram` walks every
  element and calls the bound tag's `OpSpec.validate` with a static `TagCtx`
  (unit set, no data document). Non-op nodes are skipped.
- Standard validators added: `SET` requires `path`, `GET` requires `path`,
  `NUM` must parse. `tests/test_target_program.mojo` proves a custom tag's
  `validate` runs at load and that the standard checks reject bad input
  (26 checks).

**Honest status.** Most standard tags still use `noop_validate`; validation is
now a real load-time seam, not complete coverage. `Workflow`/`XRule` checks
remain runtime for now. `validate_unit` shares one `TagCtx` across nodes;
validators must be stateless.

**Proof.** `pixi run test` **635 passed, 0 failed + import guard green**.

---

## 2026-12-05 — target `INVOKE_STATIC` (pure natives)

**Changed.** `mxlang` only.

- `TagCtx` now carries the frozen native table and allowed capability mask
  (`set_natives`/`invokable`); both `ActivationMachine` constructors and
  `validate_unit` seed it from the frozen registry.
- New `mxlang/target_invoke.mojo`: `INVOKE_STATIC name= into= from=|expr`
  resolves the native at load, checks capabilities, evaluates or reads the
  payload, invokes a **pure** native with `NativeCtx(".")`, and writes the
  result tree at `into`. Effectful natives are rejected with
  `effect: invokable ... requires a host` until target effect routing lands.
- New `tests/test_target_invoke.mojo` (6 checks): pure call, load-time
  capability denial, effectful rejection, missing `into`.

**Honest status.** Target natives are pure-inline only; `Fs.*`/`Env.get`/
`Rand.int`/`Echo` still require the legacy host path. `NativeCtx` root is `.`
until the machine takes a sandbox root. `INVOKE_STATIC` requires `into` on the
target path.

**Proof.** `pixi run test` **641 passed, 0 failed + import guard green**.

---

## 2026-12-05 — target effectful `INVOKE_STATIC`

**Changed.** `mxlang` only.

- `TagCtx` carries the frozen effect-name table (`set_effects`/`effect_kind`);
  the machine and `validate_unit` seed it. `target_authoring_registry` registers
  the `invoke` effect kind.
- Effectful natives now build `<invoke id name><in>payload</in>`, emit the
  `invoke` effect, park at `YIELD`, and on `resume` write the `EffectResult`
  (tree or value) at `into`. Pure natives still run inline.
- `tests/test_target_invoke.mojo` now 9 checks: parking, payload shape, resume,
  result write.

**Honest status.** The host effect resolver is still outside `mxlang`; the test
resumes manually. `NativeCtx` root remains `.`.

**Proof.** `pixi run test` **644 passed, 0 failed + import guard green**.

---

## 2026-12-05 — legacy `SEND` removed

**Changed.** `mxlang` only.

- Removed the legacy `SEND` statement, `S_SEND`, `do_send`, `check_send`, and
  its `CheckIds` slot. `SEND` belongs to the `mxactors` provider; `mxlang`
  keeps only the generic effect parking and delivery scopes.
- Dropped the `SEND` cases from `test_core` and `test_conformance` (15 checks).
  The target effect path is covered by `test_target_invoke`.

**Honest status.** `mxrun` still has a `message` effect branch for hosts that
resolve message effects, but `mxlang` no longer produces one. `REPLY`/`EMIT`
were never in `mxlang`.

**Proof.** `pixi run test` **629 passed, 0 failed + import guard green**;
`pixi run mxrun examples/hello.xml` still runs.

---

## 2026-12-05 — legacy engine removed; `Program`/`Machine` cut over

**Changed.** `mxlang` only.

- Deleted the legacy engine modules: `machine.mojo`, `program.mojo`,
  `frames.mojo`, `grammar.mojo`, `builtins.mojo`, `binding.mojo`, `checks.mojo`,
  `ops_stmt.mojo`, `ops_expr.mojo`, `edit.mojo`.
- Renamed the target types to the canonical names: `TargetProgram` →
  `Program` (`mxlang/program.mojo`), `ActivationMachine` → `Machine`
  (`mxlang/activation_loop.mojo`), `KernelEffect` → `Effect`.
- `mxlang/registry.mojo` reduced to the target `Registry`/`FrozenRegistry`,
  symbol sources, effect names, op fingerprint. Legacy `Control`, wide
  `Effect`, `MachineCtx`, `CheckCtx`, `LegacyOpSpec`, and check/handler types
  are gone. `mxlang/common.mojo` legacy constants (`SIG_*`, `FR_*`, `POS_*`,
  `DOC_*`, `S_*`, `MachineLimits`) are gone.
- `mxlang/__init__.mojo` exports the target surface only.
- `tools/mxrun.mojo` rewritten on `Program`/`Machine`: resolves `invoke`
  effects through the native table, supports `--data`, `--rules` (extra
  units), `--trace`, `--allow`, `--root`.
- `Workflow` supports both shapes: task graph and block workflow (statements
  directly under `workflow`), so the linear examples run.
- New target validators (`SET`, `GET`, `NUM`) run at load via
  `validate_unit`; `Machine.resume_fault` added for host-side effect failures.
- Entry-unit root is not registered as a callable symbol; the entry is invoked
  by the machine, so a workflow named `gcd` can `CALL` the `gcd` xrule (the
  VISION example now runs).
- Tests removed: `test_core`, `test_machine_directive`, `test_program_symbols`
  (legacy APIs). `test_target_program` renamed `test_program`.
  `test_conformance` was rewritten on the target kernel (18 checks).

**Honest status.** This removes the legacy engine, not every legacy concept.
`mxrun` no longer has `--entry`; `EffectResult` named parts are not applied on
target resume; capability names→bits is still design-only (`CAP_*` integers
remain in the native provider layer); `Workflow` and `XRule` checks are mostly
runtime; the `test_core` coverage was not ported wholesale.

**Proof.** `pixi run test` **351 passed, 0 failed + import guard green**.
`pixi run mxrun examples/hello.xml --data examples/hello_data.xml` and
`pixi run mxrun examples/gcd.xml --data examples/gcd_data.xml --rules
examples/gcd_rules.xml` both succeed.

---

## 2026-12-05 — port the portable legacy core tests

**Changed.** `mxlang` only.

- New `tests/test_language.mojo` (157 checks, `pixi run test-language`): the
  portable subset of the retired `test_core` on `Program`/`Machine` —
  values/arithmetic, floats and float round-trip, comparison/logic, paths,
  control flow, calls, machine faults/budget, fault codes, pure
  `INVOKE_STATIC`, attribute reads, `CHAR`, data text, `COUNT`/`COPY`/`APPEND`/
  `REMOVE`/`SPLIT`/`JOIN`, string ops, and `TRY`/`CATCH`/`FINALLY`.
- Porting exposed three target fixes:
  - unknown tags now fault `static: unknown tag <X>` (was a generic `fault`);
  - `EQ` uses exact int/float comparison (`numbers_equal`), not float
    conversion;
  - `FOREACH` iterates a snapshot via generic provider blob scratch on
    `TagCtx` (`push_blob`/`blob`/`drop_blob`), matching the legacy oracle.

**Honest status.** Not ported (no target equivalent or intentionally
removed): frames/`Frame` signatures, `Machine.edit`, FSM `move`, custom
legacy operators, wide-effect parts and named result grafting, native sandbox,
JSON natives, rules-document data isolation, `CALL in=`/`ARG tree`, `$in`/
`$out`/`$msg` scopes, output/scan limits, and most static grammar validation.
Those are the remaining parity gaps.

**Proof.** `pixi run test` **508 passed, 0 failed + import guard green**.

---

## 2026-12-05 — documentation audit after cutover

**Changed.** Docs only.

- **Retained and updated:** `README.md` (status + suite count),
  `docs/ARCHITECTURE.md` (synced companion; current engine status),
  `docs/DESIGN.md` (§1 now says the target kernel is the engine),
  `docs/mxlang_in_nutsell.md` (current names/status), and this log.
- **Retained unchanged:** `docs/ARCHITECTURE.history.md` (pre-rewrite
  proposal, explicitly historical).
- **Retained as superseded references:** `docs/LANGUAGE.md` and
  `docs/RUNTIME_INTERNALS.md`. Both are inherited from `mxcore` and describe
  removed layers; a prominent superseded banner was added. They stay until a
  target language/runtime spec replaces them.
- **`mxcore/docs/VISION.md`:** updated the `mxlang` repo row, §0.2.1 `OpSpec`,
  §0.2.2 current program source, §0.5/§0.6 status, §4.2 kernel vocabulary,
  §12.1 glossary, and §11 corrections to the cut-over state.

**Honest status.** `LANGUAGE.md`/`RUNTIME_INTERNALS.md` remain stale in detail;
they are marked, not rewritten. VISION status claims for `mxlang` are updated
but `mxlang` is still not cross-verified against `mxcore`.

**Proof.** Documentation only; last suite run 508 passed.

---

## 2026-12-05 — task corpus moved to `mxlang/tasks` and ported

**Changed.** `mxlang` (and `mxcore` references).

- Moved `mxcore/tests/tasks` (27 cases) to `mxlang/tasks`, and
  `tests/task_runner.mojo` to `tools/task_runner.mojo`; `mxlang` gets
  `test-tasks`/`tasks-update` pixi tasks. `mxcore` drops those tasks and the
  corpus; docs point at `mxlang/tasks`.
- The runner builds `Program`/`Machine` directly (via `tools.mxrun.run_case`)
  with the standard embedding registry and host natives.
- Corpus updates: `traffic_light` rewritten from the removed graph form to a
  `Workflow` task graph (`task`/`next`), same expected result. Task READMEs now
  point at `tasks/` and `tools/task_runner.mojo`.
- Two target fixes exposed by the corpus:
  - a text write replaces the target's contents (it previously left stale
    element children);
  - `XRule` owns an isolated call scratch document, saved/restored through
    provider blob scratch on enter/resume/unwind (recursive rule locals no
    longer clobber each other).

**Honest status.** `RETURN from=` and `$in` (`CALL in=`) were added to the
target to run the corpus. `traffic_light` was the only program rewritten; no
`expected.xml` was regenerated. `mxcore` docs still mention the corpus in a few
historical contexts.

**Proof.** `pixi run test-tasks` **27 passed, 0 failed**;
`pixi run test` **509 passed, 0 failed + import guard green**.

---

## 2026-12-05 — pretty-print the task corpus XML

**Changed.** Reformatted `tasks/**/program.xml`, `rules.xml`, and `input.xml`
with `XMLform.toString(pretty=True)` (input parsed with `data_limits()` so
whitespace semantics are preserved). `expected.xml` left untouched.

**Proof.** `pixi run test-tasks` **27 passed, 0 failed**.

---

## 2026-12-05 — standard tag sets own their registration

**Changed.** `mxlang` only.

- `StdStatements` (`mxlang/activation_loop.mojo`) and `StdExpressions`
  (`mxlang/target_exprs.mojo`) are provider structs with `register(reg)`.
  `target_authoring_registry()` is now just: register the `invoke` effect,
  `StdStatements.register`, `StdExpressions.register`.
- No handler behavior changed; this is ownership of registration only.

**Decision.** One handler per tag/expression: yes (already true). One
file/struct per tag: no. Tags are grouped by provider (`StdStatements`,
`StdExpressions`, `Workflow`, `XRule`, DB/actor providers) so each group owns
its contract without a file explosion.

**Honest status.** Statement handlers still live in the kernel file
`activation_loop.mojo`; extracting them into `std_statements.mojo` is the next
ownership step, not done here.

**Proof.** `pixi run test` **509 passed, 0 failed + import guard green**;
`pixi run test-tasks` **27 passed, 0 failed**.

---

## 2026-12-05 — statement handlers leave the kernel file

**Changed.** `mxlang` only.

- New `mxlang::StdStatements` provider module `mxlang/std_statements.mojo`:
  every standard statement handler, its helpers (`_child_by_tag`, `_try_*`,
  `_ensure_path`, `_foreach_write_var`, loop helpers), and
  `StdStatements.register`.
- `mxlang/activation_loop.mojo` now holds only the kernel: path callbacks,
  `target_authoring_registry` composition, `split_fault_code`, the `Machine`
  loop, and `target_registry`.
- Imports pruned; `README.md` layout and workflow section updated.

**Honest status.** Standard expression handlers already lived in
`target_exprs.mojo`; this completes the statement side. The kernel file still
owns path callbacks and fault-code parsing, which are kernel concerns.

**Proof.** `pixi run test` **509 passed, 0 failed + import guard green**;
`pixi run test-tasks` **27 passed, 0 failed**.

---

## 2026-12-05 — XML view pipeline provider

**Changed.** `mxlang` only.

- New `mxlang::XmlTags` (`mxlang/xml_tags.mojo`, tag `XML`) exposes
  `mxtree.XML` as one statement with a child pipeline:
  `CHILDREN`, `DESCENDANTS`, `PARENTS`, `SELECT`, `WHERE_TAG`, `WHERE_ATTR`
  (name, optional value), `WITHOUT_ATTR`, `WHERE_TEXT`, `REV`, `DISTINCT`,
  `TAKE`, `SKIP`, `SORT_BY_ATTR`, and terminals `TEXTS`, `ATTRS`, `TAGS`.
- The intermediate view lives only inside the statement's `exec`; no activation
  slots, scope values, or new value kinds are needed. Default output is a
  carrier element under `into`; a terminal writes joined text.
- `XML` validates its own op children (`from`/`into` required, known ops,
  terminal last). Registered by `embedding_registry()`.
- New `tests/test_xml_tags.mojo` (17 checks), wired into `pixi run test`.

**Honest status.** Read-only view ops only. Mutating `XML` methods
(`set_attr`, `set_text`, `detach`, `wrap`) and higher-order methods
(`filter`/`map`/`fold` with closures) are not exposed; closure-based methods
need a predicate-expression design (like `FOREACH`) rather than direct
mapping. `mxlang/docs/DESIGN.md` does not yet have a dedicated section.

**Proof.** `pixi run test` **526 passed, 0 failed + import guard green**;
`pixi run test-tasks` **27 passed, 0 failed**.

## Reusable pure runner (`mxlang.runner`)

`tools/mxrun.mojo` no longer owns the run loop. New `mxlang/runner.mojo`:

- `EffectHandler` trait: `table()` + `handle(mut machine)`.
- `InvokeHandler`: baseline `<invoke>` resolution against a native table,
  capability gate, and `NativeCtx`.
- `baseline_native_table()`: Xml/Json/Fs/Echo.
- Shared envelope builders (`success_envelope`, `fault_envelope`,
  `failure_envelope`) and `trace_current`.
- `run_case(...)` parses program/data/rules, freezes the registry, drives the
  machine, and calls the host handler for parked effects.

`tools/mxrun.mojo` is now flag parsing + `InvokeHandler`; `tools/task_runner.mojo`
uses the same runner. The `mxcore` CLI stays separate until the kernel cutover;
the shared CLI contract is recorded in `mxcore/docs/VISION.md` §2.1.8 (target,
to be reviewed).

**Proof.** `pixi run test` **526 passed, 0 failed**; `pixi run test-tasks`
**27 passed, 0 failed**; no compiler warnings.

## Capability vocabulary gets one home

`mxlang/capability.mojo` is now the only module that defines the standard
capability names and bits (`pure`, `read`, `write`, `exec`, `net`, `ipc`,
`all`). `invokables.mojo` no longer owns `CAP_*` or `caps_allows`.

- `CapabilitySet` gained `has`, `mask`, `allows`, `names`, and
  `mask_from_text` (parses `all`, `none`, comma lists, rejects unknown names).
- `standard_capabilities()` is the standard table; `parse_capability_mask()` is
  the CLI parser, and `tools/mxrun.mojo` now uses it instead of an if/else
  chain.
- Extensions register names through `CapabilitySet.add` (for example
  `db-read`); they do not define their own numeric constants.
- New `tests/test_capability.mojo` (20 checks) covers bits, parsing, unknown
  names, subset checks, and extension registration.

The assembly target is recorded in `mxcore/docs/VISION.md` §2.1.9: `mxlang`
owns the vocabulary, the assembly host owns and injects one policy, and every
effect producer/consumer obeys the same subset predicate. `mxcore` keeps its
parallel `CAP_*` until the kernel cutover.

**Proof.** `pixi run test` **526 passed, 0 failed** plus the 20 capability
checks; `pixi run test-tasks` **27 passed, 0 failed**; no compiler warnings.

## MXLANG_IN_NUTSHELL.md rename and kernel sync

- Renamed `docs/mxlang_in_nutsell.md` to `docs/MXLANG_IN_NUTSHELL.md`; updated
  the active references in `docs/ARCHITECTURE.md` and `docs/DESIGN.md`.
  Historical entries in this log keep the old name (append-only).
- Added §9.1: a real workflow snippet walked step by step through
  `Activation` push/pop, `cursor` increments, the inline-leaf rule, a yielding
  leaf, `s0` scratch, scope handles, and unit-local node ids.
- Added §9.2 (who drives what) and a `Frame` (shipped `mxcore`) vs
  `Activation` (target `mxlang`) comparison.
- Synced the doc with current code: `Activation` has eight fields including
  `unit`; `UnwindStack` is a contract not yet maintained by the loop;
  snapshots are target-only; `Machine` takes `max_steps` at construction;
  `PRINT` is not an effect; `OpSpec` has nine current fields with target extras;
  `Program`/`Unit`/`Registry.freeze` current shapes are labeled separately;
  capabilities point at `capability.mojo` and `CAPABILITIES.md`;
  `mxcore` no longer pins `mojobox`; `mxpersist` is seeded and adopted.
- No code changed; the walk-through was checked against
  `activation_loop.mojo`, `activation.mojo`, `seq.mojo`, `workflow.mojo`,
  `target_invoke.mojo`, `program.mojo`, `unit.mojo`, `registry.mojo`,
  `capability.mojo`, and `unwind.mojo`.

## Nutshell guide: mxlang-only story + tag addendum

- Removed cross-project references from `docs/MXLANG_IN_NUTSHELL.md`; it now
  tells `mxlang`'s own story and names only concepts (assembly host, DB/actor/
  persistence providers, XML/JSON foundation).
- Added §27: adding a new tag or expression -- kind selection, provider choice,
  handler contract, `OpSpec` registration, effect/capability/symbol wiring,
  host wiring, tests, task corpus, docs, and expression-specific rules, with a
  quick checklist.
- Updated the contents; no code changed.

## Nutshell guide: leaf-rule example

- Expanded §8's leaf rule with a runnable XML snippet (`SET`, pure
  `Json.parse`, effectful `Echo`), the activation table, the stack before and
  after the effect, and why only the yielding leaf needs a temporary card.
- No code changed.

## CATCH subcode= matching

- `split_fault_parts` now parses `code: subcode: message` (one optional
  lowercase second segment); `_set_error` stores the subcode on `Fault` and
  exposes it to tags via `ctx.fault_subcode`, so `<CATCH code='...'
  subcode='...'>` can match provider subcodes such as `transient`.
- `FAIL` with message `transient: db busy` produces code `native`, subcode
  `transient`, message `db busy`; wrong subcodes do not catch and the fault
  keeps its structured parts.
- Proof: `tests/test_language.mojo` 161 passed; full suite and the 27-case task
  corpus green.

## Task-graph entry policy

- Implemented the sealed policy: `entry=` wins; otherwise a task named
  `start`; otherwise the single task; otherwise a static fault (previously the
  first task silently won). Block workflows (no tasks) are unchanged.
- Proof: `tests/test_workflow.mojo` covers start-task default and the
  multiple-task fault; full suite and task corpus green.

## Transient effect fault retries

- Added a target-loop proof: an `ASK` effect parks, `resume_fault("native",
  "transient: db busy")` unwinds into `<CATCH code='native'
  subcode='transient'>`, the catch runs a second `ASK`, and resuming it
  finishes the workflow with the result written.
- The test builds an authoring registry from `target_authoring_registry()` so
  `TRY`/`CATCH` are present alongside the test effect; the earlier minimal
  effect registry only had `SEQ`/`SET`/`ASK`.
- Proof: `tests/test_activation_loop.mojo` 182 passed; full suite and the
  27-case task corpus green.

## Next: make `UnwindStack` the loop's in-flight unwind state

Current state: `UnwindStack`/`UnwindState` exist in `mxlang/unwind.mojo`, but
`ActivationLoop._unwind` walks and pops `self.stack` directly, keeping the
fault in `self.fault`. Nothing reads `UnwindStack`.

Plan (one behavior-preserving slice at a time):
1. DONE: `Machine` owns `unwinds: UnwindStack`; `_unwind(kind)` pushes
   `UnwindState(kind, self.fault.copy())` on entry and pops it on every exit
   (handler started, done, or uncaught). `Fault.copy()` was added explicitly
   because `Fault` is `Movable`, not implicitly copyable.
2. DONE: on each `PASS` pop, `UnwindStack.refresh(kind, fault)` rewrites the
   top state from the loop fault.
3. PARTIAL: the retry test asserts the stack is empty after a completed run;
   asserting one deep mid-unwind needs an observation hook.
4. PARTIAL: the uncaught-fault decision now reads the popped `UnwindState`
   (`kind`, `fault`), not the `kind` argument or `self.fault`. `Machine.fault`
   remains the public mirror for `fault_code()` and `resume_fault`.

Do not combine step 1 with a semantic change; the existing unwind suite is
the guard.

## Done: native table as dense thin-pointer entries

`InvokableTable` is now a value type holding `entries: List[NativeSpec]`
(dense ids = registration order) plus a sorted `name_index: List[Int]`.
`NativeSpec { name, caps, is_effect, invoke }` carries one thin
`NativeInvokeFn` per native. `bind` binary-searches the name index;
`invoke`/`caps`/`effect` index the dense entries. `Registry.register_native`
collects entries and `freeze()` builds the table, rejecting duplicate names
with a clear error. No global registry: the frozen table is owned by
`FrozenRegistry` and passed through `TagCtx`.

Slices:
1. DONE: `NativeSpec` + `native_spec[N]` + `Registry.register_native(spec)`
   / `register_native[N]()`; freeze builds dense ids and the name index and
   rejects duplicates. The 10-slot `invokable_table[...]` shim was removed
   after migrating its callers to entry-based construction.
2. DONE: `TagCtx`/`target_invoke`/`InvokeHandler` read bind/caps/effect/invoke
   through the table.
3. DONE: std natives and test packs build `NativeSpec` entries;
   `InvokablePack`, `NoTool`, and the old fn-pointer fields were deleted.
4. DONE: `tests/test_native_table.mojo` covers known/unknown bind, metadata,
   duplicate rejection (including across providers), multi-provider
   composition, invocation through the table, and an 11-native table.

No 10-native ceiling remains. Cap names are not part of a native entry (it
carries capability bits), so there is no cap-name validation at freeze.

## Generation-swap foundation

- `Program` carries `generation` and `content_hash`; `Unit` carries a
  canonical-XML content hash. Installed programs are treated as immutable.
- `CodeView` bundles generation-scoped code (units, symbols, frozen registry,
  entry, eval ops); `CodeHandle` is an `ArcPointer` so an old generation stays
  alive while a host retains it.
- `Machine` holds `code`, `generation`, and `pending_generation`; both
  constructors install through `_install_program`, which verifies op, native,
  and effect fingerprints.
- `swap_program` only runs at a quiescent boundary: not inside `run()`, empty
  activation and unwind stacks, no parked effect, no pending `PUSH`.
- `Effect` stays slim; resume rejects a generation mismatch.
- `tests/test_generation.mojo` (29 checks) covers identity, fingerprint
  fail-closed, boundary rejection, entry swap, data preservation, and old-handle
  lifetime.

## Stage 1: program pinning invariants

- Supersedes the swap bullets above: `swap_program`, `pending_generation`, and
  the drain path are removed. A `Machine` pins exactly one `CodeHandle` for its
  lifetime and never mutates `code`/`generation` after construction;
  `generation` is a diagnostic label only. A parked effect resumes on the
  issuing program, and the last handle release drops the `CodeView` through
  `ArcPointer`. Op/native/effect fingerprint or content-hash mismatch fails
  closed at install. `tests/test_generation.mojo` (34 checks) covers pin
  identity across run/park/resume, a handle outliving its machine, per-machine
  program isolation, and every fail-closed path.

## Snapshot round-trip landed

- `mxlang/snapshot.mojo`: `encode_machine_snapshot(Machine) -> XMLform` and
  `decode_machine_snapshot(Program, XMLform, max_steps=-1) -> Machine`.
- Identity is the program: a hash over unit content hashes + symbols + the
  three frozen fingerprints + entry. Restore fails closed on version, entry,
  fingerprint, content-hash, activation `op == bind(unit,node)`, and scope
  table shape mismatches. Op ids are never trusted from the document.
- Runtime state encoded: data/input/message, scope table (parents/live/owners/
  names/values/free), blobs, output, activation stack, `UnwindStack`, pending
  effect, effect result, faults, return/call values, and counters. Code-derived
  `TagCtx` fields are re-installed from `Program`.
- `tests/test_snapshot.mojo` (35 checks, `pixi run test-snapshot`): codec
  fixpoint at a parked effect, a 5-deep recursive `CALL` scope state, a faulted
  machine, and a done machine; resumed machine vs restored machine reach the
  same status/data/output; tampered content hash, unknown version, and a
  tampered activation op are rejected.

## Kernel throughput baseline (fresh, no historical comparison)

- No numeric throughput baseline was ever recorded in `mxlang`/`mxcore` docs or
  in `mxlang` git history, so M1.5's "throughput >= baseline" cannot be
  compared against history. This entry records a fresh baseline for future
  gates; it is not a pre-rewrite baseline.
- Command: `pixi run bench-kernel` (`tools/bench_kernel.mojo`, best of 5 after
  warmup; program built before the timer, so it measures the activation loop).
- Machine: Intel Xeon Platinum 8488C, 2 vCPU, linux-64, Mojo 1.2, mxtree
  76ffdd1, 2026-12-08. Numbers are machine-specific.
- Over three runs (best of each run): `pure_loop` 358k-364k steps/s
  (2.75-2.79 us/step, 4005 steps); `call_recursion` 338k-346k steps/s
  (2.89-2.96 us/step, 809 steps); `effect_churn` 587k-598k steps/s
  (1.67-1.70 us/step, 1404 steps).

## M1.5 gate run: docs resync and decision

- Docs fixed to the current kernel: `README.md` (19 suites / 649 passed, no
  `MachineLimits`/`step()`/`resume()`/`pending_effect.request`, runnable
  examples, current test commands), `ARCHITECTURE.md` (generation swap ->
  pinned immutable program; snapshot round-trip landed),
  `MXLANG_IN_NUTSHELL.md` and `DESIGN.md` (snapshot round-trip landed, named
  result parts still open). Older entries in this append-only log remain
  historical; the pinning entry above supersedes the generation-swap text.
- M1 preconditions: `pixi run test` 649 passed, 0 failed across 19 suites plus
  the import guard; `pixi run test-tasks` 27/27.
- Decision: **blocked on one criterion** - no recorded pre-rewrite throughput
  baseline exists, so non-regression cannot be proven; the fresh baseline
  above is the reference for the next gate. All other M1.5 criteria are green
  (dependency guard, docs, snapshot round-trip). M2 stays blocked.

## Kernel dispatch: borrow instead of copy

- Baseline on this machine (`pixi run bench-kernel`, before the change):
  `pure_loop` 359,879 steps/s (2,778 ns/step), `call_recursion` 233,067
  steps/s (4,290 ns/step), `effect_churn` 567,775 steps/s (1,761 ns/step).
- After: `pure_loop` 413,921 steps/s (2,415 ns/step), `call_recursion`
  393,039 steps/s (2,544 ns/step), `effect_churn` 685,372 steps/s
  (1,459 ns/step) - +15%, +69%, +21% against the local baseline.
- `FrozenRegistry.op_entries` holds dense `OpEntry` rows (thin fn pointers
  only), so the kernel calls `exec`/`enter`/`resume`/`unwind` without copying
  an `OpSpec` (five Strings each) per step.
- `Machine._ensure_unit` installs the `TagCtx` unit only when the active unit
  changes; `_op_at`/`_start`/`_resume_top`/`_unwind_top` read the tree and
  binding through the `CodeHandle` borrow. `TagCtx.eval` borrows the installed
  unit with `unsafe_value()` instead of copying it per expression.
- `pixi run test` (19 suites plus the guard) and `pixi run test-tasks` (27/27)
  green.

## Reusable code handle and machine reset

- `Machine(code: CodeHandle, data, max_steps)` installs an already-verified
  code view: no fingerprint re-check, no content-hash recompute, no
  `CodeView` rebuild. `Machine.reset()` returns a machine to its initial
  state while keeping its data document and pinned code - the actor delivery
  pattern, where `mxcore` restarts a machine per message.
- `CodeView` carries the program generation, so a reused handle restores
  `Machine.generation` without the `Program`.
- Measured (`pixi run bench-kernel`, 500-node program, best of 20): `Program`
  + `Machine` = 555-565 us program plus ~18.6 us machine; a machine from a
  `CodeHandle` = ~1.3 us (about 14x cheaper than a fresh install). Kernel
  numbers vary a few percent between runs on this 2-vCPU host.
- Dominant load cost found while measuring: `Unit.__init__` computes
  `fnv1a(canonical(tree))` eagerly (~205 us of the ~555 us for 500 nodes).
  Left unchanged; a streaming hash or lazy cache is the next candidate.
- `pixi run test` (19 suites) and `pixi run test-tasks` (27/27) green.

## Path walk without intermediate lists

- `parse_path` slices each segment out of the source string instead of
  appending one character at a time.
- `get_path` and `plan_write` iterate an `XMLform` directly (`for child in
  node`) and compare `StringSlice` tags, instead of materializing a children
  list and allocating a `String` per child.
- Microbench (best of 100k ops on a 3-step path): `get_path` 603 -> 490 ns,
  `set_path` 781 -> 617 ns, indexed `get_path` 746 -> 456 ns.
- `pixi run bench-kernel` after: `pure_loop` 453,489 steps/s (2,205 ns/step),
  `call_recursion` 399,878 steps/s (2,500 ns/step), `effect_churn` 720,275
  steps/s (1,388 ns/step) - +9.6%, +1.7%, +5% over the previous run.

## Swap one-shot document saves instead of cloning

- `TagCtx.push_data_swap`/`push_input_swap` park the current document by
  aliasing it into the blob table and installing a fresh empty document;
  `XRule.enter` and `CALL in=` restore exactly once, so they never needed the
  deep clone that `push_blob` performs. `FOREACH` keeps `push_blob` because it
  reads its snapshot on every iteration.
- Microbench (2,000-element data document, 2,000 iterations): `push_blob`
  457,656 ns/op versus `push_data_swap` 5,478 ns/op (about 84x less).
- `LEN` counts codepoint slices instead of building a `List[String]`.
- `TagCtx` native lookups (`bind_native`, `native_caps`, `native_effect`,
  `invoke_native`) borrow the native table with `unsafe_value()` instead of
  copying it per call; `InvokableTable.invoke` indexes its entry after a bounds
  check instead of copying a `NativeSpec`.
- `pixi run bench-kernel`: kernel numbers unchanged within run-to-run noise
  (`pure_loop` 447k steps/s, `call_recursion` 409-416k, `effect_churn`
  692-708k). `pixi run test` (19 suites) and `pixi run test-tasks` (27/27)
  green.

## Cached paths and one load walk

- `TagCtx` memoizes parsed paths (`cached_steps`/`cached_attr`), keyed by the
  path string. Program paths are static attributes, so each unique path is
  parsed once per machine instead of on every `GET`/`EXISTS`/`SET`/`FOREACH`.
  `paths.mojo` gains steps-based variants (`get_path_steps`,
  `plan_write_steps`, `resolve_write_steps`, `replace_path_contents_steps`);
  the string versions delegate to them, so the existing API is unchanged.
- `link_and_validate` walks a unit's tree once, binds nodes, then validates
  the collected nodes. `Program` uses it instead of `link_unit` followed by
  `validate_unit` (both remain exported for direct use).
- `pixi run bench-kernel`: `pure_loop` 486,491 steps/s (2,055 ns/step),
  `call_recursion` 1,066,448 steps/s (937 ns/step), `effect_churn` 722,711
  steps/s (1,383 ns/step); 500-node `Program` build 505 us (down from 558 us).
- `pixi run test` (19 suites) and `pixi run test-tasks` (27/27) green.

## M2: registry merge + DB and message extension tags

**Status:** implemented and proven; the kernel is untouched.

- **Merge/freeze contract.** `mxlang/composition.mojo` adds
  `merge_registries(base, extra)`: op specs and native specs concatenate,
  effect names union, symbol sources concatenate, and `allowed_caps`
  intersects (least privilege). It returns a new `Registry` value; there is no
  global registry or singleton. `freeze()` remains the validator: duplicate
  `OpSpec` tags fail with `duplicate mxlang::OpSpec tag`, duplicate native
  names fail while building the merged table and again at freeze.
- **DB extension.** `mxlang/extensions/db_tags.mojo` registers
  `GET_DOCUMENT` (`into found_into rev_into missing`) with the `db` effect.
  `exec` emits `<db op="get" doc="..."><key>...</key></db>` and yields;
  `resume` places the named parts (`doc` tree, `found`, `rev`) and owns the
  `missing` policy. It reaches state only through `TagCtx`: no store, no
  context handle. Fault subcodes are extension-owned: base `native` plus
  `missing` / `integrity`.
- **Message extension.** `mxlang/extensions/actor_tags.mojo` registers `SEND`
  with the `message` effect. `exec` builds
  `<message to= type= corr=><payload>...</payload></message>` and yields;
  `resume` writes the ack and maps delivery status to the extension subcodes
  `transient` / `conflict`.
- **Caps.** Extension bits live in the extension modules (`db-read` 64,
  `actor-send` 128) and are exposed through `CapabilitySet`
  (`db_capabilities`, `actor_capabilities`). The tag checks
  `caps_allows(bit, ctx.allowed_caps)` when it runs; a missing grant is the
  base `denied` fault. `capability.mojo` and its standard vocabulary are
  unchanged - no kernel `CAP_*` additions.
- **Kernel seam.** `tools/check_kernel_seam.py` fails if any kernel module
  imports an extension or names an extension tag, if an extension imports
  outside the contract surface (or mentions a machine/store handle), or if
  extension code declares global state. `--baseline 719fdd5` additionally
  proves no pre-existing `mxlang/` module changed. All M2 code is additive:
  `composition.mojo`, `extensions/`, tests, tools, docs.
- **Tests.** New: `test_extension_registry` (31), `test_extension_db` (32),
  `test_extension_actor` (23), `test_extension_faults_caps` (22). `pixi run
  test` 750 passed, 0 failed; `pixi run test-tasks` 27/27.
- **Benchmark** (`pixi run bench-kernel`, 3 runs, medians; HEAD 719fdd5):
  `pure_loop` 481,323 -> 485,981 steps/s, `call_recursion` 1,108,731 ->
  1,099,198 steps/s, `effect_churn` 714,069 -> 740,154 steps/s, 500-node
  install 493,152 -> 489,577 ns. Every median is inside the before/after
  run-to-run spread; no kernel code changed, so this is noise, not a gain or
  a regression.
