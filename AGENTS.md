# AGENTS.md

## Standalone and branch policy

- `mxlang` is on `main`; its **only** dependency is `mxtree` on `main`.
  Never add `mxcore`, `mojobox`, `mx-http`, `mxdb-pg`, `mxpersist`, `mxactors`,
  or any other repo as a dependency or import.
- Reference repos are checked out on `<repo_name>_vision`: `mxcore` →
  `mxcore_vision`, `mojobox` → `mojobox_vision`, `mx-http` → `mx-http_vision`,
  `mxdb-pg` → `mxdb-pg_vision`. Read them for reference only; they are not
  dependencies.
- The driving document is `/home/ubuntu/mxcore/docs/VISION.md`. During the
  `mxlang` revamp, writes to `mxcore` are limited to
  `/home/ubuntu/mxcore/AGENTS.md` and `/home/ubuntu/mxcore/docs/VISION.md`;
  do not touch any other `mxcore` file.
- When `mxtree` changes: commit/push its `main`, bump the pinned rev in
  `pixi.toml`, and regenerate `pixi.lock`. When `mxlang` changes: commit/push
  its `main`. Do not claim a test green from an unpinned checkout.

## Commands
- Work from the repo root; requires pixi/Mojo >= 1.2.0. Library code is source-imported with `-I .`; there is no package build step.
- `pixi run test` = 11 test suites + import guard: `test-core`, `test-graph`, `test-conformance`, `test-op-spec-registry`, `test-callable`, `test-bind`, `test-link-check`, `test-program-symbols`, `test-machine-directive`, `test-tag-ctx`, `test-link-unit`, `check-no-forbidden-imports`. `pixi run precompile` writes gitignored `dist/mxlang.mojoc`.
- Focused: `pixi run test-core|test-graph|test-conformance|test-op-spec-registry|test-callable|test-bind|test-link-check|test-program-symbols|test-machine-directive|test-tag-ctx|mxrun`.
- `pixi run mxrun program.xml [--data d.xml] [--rules r.xml] [--trace] [--allow pure,read,write,exec,net,ipc,none,all] [--root DIR]` prints one `<RESPONSE>` XML envelope on stdout and exits non-zero on failure.
- Tests are standalone `mojo run` programs using `main()` and hand-written `Tally` checks, not an auto-discovering framework; call new test functions from `main`.
- `mxtree` is a pinned git dependency in `pixi.toml`. Local edits to `/home/ubuntu/mxtree` are invisible until the rev is bumped and `pixi.lock` is regenerated.

## Scope and layout
- `mxlang/` = pure interpreter: Workflow + XRules + Effect. No actors, services, scheduler, persistence, networking, or DB statements.
- The package was cookie-cut from `mxcore.core`; the `db_ops` module and `GET_DOCUMENT`/`PUT_DOCUMENT`/`SCAN`/`REFERRERS`/`TXN` handlers, checks, clauses, capabilities, and rule-effect scanning were removed.
- `mxlang/machine.mojo` = single-machine VM; `grammar.mojo`/`checks.mojo`/`builtins.mojo` = validation and table-driven dispatch; `registry.mojo` = `Registry`, `LegacyOpSpec`, `Effect`, transitional `Control`; `op_spec.mojo` = target `OpSpec` + context-aware tag method contracts; `tag_ctx.mojo` = kernel-provided `TagCtx` (eval/path callbacks, scope, steps, fuel); `unit.mojo`/`callable.mojo`/`bind.mojo`/`link_check.mojo` = target program/linking pieces; `activation.mojo`/`directive.mojo`/`unwind.mojo` = target kernel records; `natives.mojo` = built-in invokables.
- `tools/mxrun.mojo` = CLI runner and reference effect resolver.
- `tests/` holds the 11 suites + import guard. `examples/` holds runnable workflows and Mojo demos. `docs/LANGUAGE.md` and `docs/RUNTIME_INTERNALS.md` are inherited reference docs and still mention removed layers; trim them as the pure surface settles.
- Imports: `from mxtree import XMLform` for tree types; `from mxlang import ...` for interpreter types.

## Engineering rules
- **Performance is a must.** Avoid avoidable allocations, clones, parses, or scans in stepping, path lookup, and effect handling.
- **No hidden I/O in the interpreter.** Every side effect is an explicit `Effect` request resolved by the caller.
- **No spaghetti.** Prefer typed structs/enums, `match`, registries, table-driven dispatch, and small handlers over long `if/else` chains.
- **XML processing is expensive.** Parse once; clone only at ownership boundaries; use paths/ids instead of rescanning trees.
- **Composability.** New syntax lands as an `OpSpec` plus a handler/check, not as branches spread across machine/grammar/runner.

## Runtime traps
- An effect parks the machine: `step()` after `STATUS_EFFECT` raises `state`; read `machine.pending_effect` and resume with `EffectResult`.
- `Machine.run(fuel)` overwrites fuel every call; budget exhaustion is `STATUS_SUSPENDED` with `fault.code == "budget"`.
- Workflow paths walk element children only, never attributes. `$in`/`$msg` scopes are set by the calling host; a bare `mxrun --data` document is the root data document, so paths start at its children.
- `graph_mode` is inferred from named node declarations; adding one changes execution mode.
- `Machine.edit()` swaps a validated `Program` and remaps frames but does not roll back data writes.
- `XMLform.copy()` aliases the arena; only `clone()` isolates. `Machine` shares a compiled `Program` behind `ArcPointer`.

## Open decisions
- Whether `tools/mxrun.mojo` should eventually expose a library runner, an actor-free host contract, or both.
- How much of `docs/LANGUAGE.md` / `docs/RUNTIME_INTERNALS.md` to trim versus keep as historical/removed-layer notes.
- Dependency workflow: when `mxtree` changes, commit/push its `main`, then bump the rev in `pixi.toml` and regenerate `pixi.lock`.

## Agent implementation guardrails (read before changing `mxlang`)
See `mxcore/docs/VISION.md` §8.1 + §0.2 + §2.1.3–§2.1.7. `docs/VISION.md` in the `mxcore` repo is the single source; current code still uses `Doc`,`Frame`,transitional `Control`,wide `Effect`,kernel `CAP_*`,`check:Int`,`Machine.edit`, but target `Unit`,`Activation`,`Directive`,`UnwindStack`,`TagCtx`,`OpSpec`,`Callable`,`bind`,`link_check` contracts already exist beside the legacy loop.

- Kernel = loop + `Activation` + scope + effect parking + fuel + faults. No `if tag=="X"`; no kind names; no hidden I/O; `mxlang` pure; effects for side effects.
- Tag owns `validate`/`enter`/`resume`/`unwind` + `exec`/`eval`. Returns `Directive` (`DONE`/`PUSH`/`STAY`/`YIELD`/`HALT`/`RAISE`/`PASS`). No `Machine`/grammar edit for a provider. No `Machine.edit`, no `Machine.before/after`, no `exit`, no `check:Int`.
- **`before`/`after`:** currently `OpSpec.before/after` `Hook->None` around `spec.stmt`. Target drops them; reintroduce only narrowly (VISION §2.1.7): `->None`, `before→exec→after`, own-scope, no effects, no `Directive` override, no cross-tag ordering. No `Machine.before/after`. Tracing → `EffectSink`/effects, not kernel hooks.
- `Program`/`Unit`; `Registry`→frozen op table + `op_fingerprint`/`native_fingerprint`; no `check:Int`/`Registry.checks`; no `Dialect`/`TagSpec`; no `main=`; no `Compiled`; no `Task`; `mxlang` NOT actors.
- Slim `Effect{kind,payload,seq}`; no `into/scope/generation/effect_id`. Fixed base faults + subcodes + `CATCH subcode=`. Caps names→bits; no kernel `CAP_*`.
- `mxactors` is a provider; no kernel changes. `mxlang` not actors. Snapshots store content hash + node ids. No spaghetti; `match`/tables. Oracle-first; proof-gated; `mxlang check`/tests. **`mxlang/spikes/` are Track-B proof, not normative semantics.**
