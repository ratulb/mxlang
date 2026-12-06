> **Scope note:** this document was inherited from `mxcore`. `mxlang` implements
> only the pure interpreter (Workflow + XRules + Effect). Sections describing
> actors, services, persistence, or `<db>` statements are historical and are
> being trimmed; the current surface is described in `README.md`.

> **Superseded status note:** this is an inherited shipped-seed reference. The
> legacy `Program`/`Machine`/`Frame`/`Control` engine, graph mode, the rules
> document, and `SEND` are removed from `mxlang`. Treat statements about those
> as historical; `mxcore/docs/VISION.md`, `mxlang/docs/ARCHITECTURE.md`, and
> `mxlang/docs/DESIGN.md` describe the current target kernel.

# Runtime Internals

**Status:** descriptive notes on shipped behavior in this repository and the
upstream `mxtree` repo (XMLform + JSON + LRU caches), fetched by pixi as a
pinned git dependency. Paths prefixed `mxtree/` refer to that repo; everything
else is in this repo. Code references are authoritative for what happens today.

- **Shipped:** implemented in the current tree (`mxcore` or `mxtree` as indicated), usually covered by tests or demos.
- **Design-only:** described in `docs/DESIGN.md` but not implemented in the current tree.
- **Open gap:** mismatch, trap or unfinished detail that callers should know about.

This is not the normative spec. `docs/LANGUAGE.md` wins for L0/L1/L2 semantics;
`docs/ACTORS.md` is the actor tutorial; `docs/DESIGN.md` sets direction. This
document answers a different question: what is actually happening underneath
those APIs, and which parts are sharp edges?

**Absolute engineering constraints:** performance is a must; each piece takes what it needs and does what it does; no spaghetti control flow/long if-else chains; XML processing is expensive (parse once, clone at ownership boundaries, no serialize/reparse in normal flow, no whole-tree rescans when path/index/cursor suffices); keep components composable and modular.

---

## 0. Runtime reality check: read this first

### 0.1 The whole path in one picture

```text
source XML text
  │ XMLform.parse(): arena owns the source text
  ▼
XMLform handle = (arena pointer, node id)
  │ Machine.__init__(): Program.clone() from program/rules, data.copy()
  ▼
Machine = Program + aliased data arena + frame stack + fuel + FSM status + fault
  │ step(): charge fuel, dispatch one statement, advance cursor
  ├─ normal ──► keep stepping until DONE, EFFECT, SUSPENDED or FAULTED
  ├─ budget ──► fault.code = "budget"; status = SUSPENDED
  ├─ fault ───► machine.fault = Fault(code, message, node, step); status = FAULTED
   └─ effect ──► pending_effect = Effect(request, into); status = EFFECT
                   │
                   │ Scheduler.run() notices STATUS_EFFECT and routes by x_tag
                   ├─ <message> request
                   │      │ fill from if absent, mint id and seq, validate, enqueue
                   │      ▼
                   │  recipient Mailbox
                   │      │ ready/pending ordering by per-sender seq
                   │      ▼
                    │  recipient $in / $msg scopes
                    │      │ $msg is headers only; payload is $in
                    │      ▼
                    │  recipient Machine turn ──► repeat
                   └─ <invoke> request
                          │ integer id selects a compile-time invokable
                           │ request carries $in; tool writes $out; driver wraps EffectResult
                          ▼
                      sender resume(result) ──► scalar text or grafted tree at into
```

The shortest truthful summary is:

> `mxlang` runs XML programs over XML data one step at a time. It never
> sends messages or calls native tools; it parks itself on an `Effect`.
> `mxcore.actors` is a local cooperative driver that turns `<message>` effects
> into mailbox deliveries and `<invoke>` effects into compile-time invokable
> calls, then resumes the parked machine. XMLform handles make this cheap by
> aliasing arenas, which also means isolation must be created deliberately with
> `clone()`.


### 0.2 Front-loaded quirk map

| Area | What it may look like | What actually happens | Rule |
|---|---|---|---|
| XMLform copy | `copy()` copies the document | `copy()` copies the handle and aliases the same arena (`mxtree/xmlform.mojo`) | Use `clone()` when you need isolation |
| XMLform clone | `clone()` is a cheap copy | `clone()` builds a new compact tree (`mxtree/xmlform.mojo`) | Clone programs and snapshots; do not clone in hot paths without need |
| XMLform iteration | Iterators yield independent copies of nodes | `XMLform` and its child iterator conform to std `Iterable`, `IterableOwned` and `Iterator`; `for`, `iter()` and `next()` yield aliasing handles for ELEMENT children only, skipping TEXT | Treat iteration as a cursor over handles; clone the tree when you need isolation |
| Stored text | API writes can store any string | `XMLArena._store()` and the parser validator both reject raw controls other than TAB/LF/CR, malformed UTF-8, surrogate encodings and `U+FFFE`/`U+FFFF`; `_store()` raises `type:` (`mxtree/xmlform.mojo`, `mxtree/xmlform.mojo`, `mxtree/xmlform.mojo`) | Assume stored text serializes and reparses unchanged |
| Whitespace text | Parsing always drops whitespace-only TEXT | `parse_data_xml()` sets `Limits.keep_whitespace=True`; programs/rules use the default `False` (`mxtree/xmlform.mojo:87-92`, `mxtree/xmlform.mojo:1449`) | Data keeps whitespace runs; program/rule runs are dropped |
| Node identity | Equal XML means same node | `sameNode()` requires same arena and same node id (`mxtree/xmlform.mojo`) | Use `sameNode()` for identity, not structural equality |
| Source positions | Cloned nodes keep line/column | `position()` can return `None` when arena offsets are absent (`mxtree/xmlform.mojo`); clone creates a new arena | Do not depend on parsed positions surviving program clones |
| Machine ownership | `Machine` owns its inputs | Program, rules and the frozen registry are shared behind `ArcPointer`, but data is only handle-copied (`mxcore/core/program.mojo:39`, `mxcore/core/machine.mojo:33-72`) | Treat external data handles as aliases of machine state |
| Registry mutation | Tags can be added at run time | Host registration happens before `Program`/`Machine` construction; the shared registry is read-only afterwards | Register custom tags before compiling; do not mutate a live machine's registry |
| Custom operations | Core source must change to add a tag | A test registers `LOG` directly from `tests/test_core.mojo` and passes that `Registry` to `Machine` | Extend from the host with `builtin_registry()` plus `register_stmt`/`register_expr` |
| Invokable registry | `INVOKE_STATIC name` is looked up by string at run time | `InvokableTable` binds `name` to a dense integer at validation; dispatch and the effect use that integer, while `name` is debug-only (`mxcore/core/invokables.mojo`, `mxcore/core/ops_stmt.mojo`) | Treat registered invokables as compile-time tools; the pack currently has 10 slots: `Xml.parse`, `Xml.serialize`, `Fs.read`, `Fs.write`, `Fs.exists`, `Env.get`, `Rand.int`, `Echo`, then `Json.parse` (id 8) and `Json.stringify` (id 9) |
| Invoke capabilities | Every registered tool is callable by every actor | `Registry.allowed_caps` and `Scheduler.allowed_caps` mask `CAP_PURE|CAP_READ|CAP_WRITE|CAP_EXEC|CAP_IPC|CAP_NET|CAP_DB_READ|CAP_DB_WRITE`; validation rejects unknown or non-allowed names with `static`, and routing has a defensive `denied` check | `CAP_DB_READ`/`CAP_DB_WRITE` are reserved bits; no shipped effect consumes them until the `db` kind lands |
| Native context | File natives use paths from the host process | `Scheduler.native_ctx` defaults to root `'.'` and is passed by copy to `InvokableTable.invoke()`; `set_native_ctx()` replaces it (`mxcore/actors.mojo:371-418`, `mxcore/actors.mojo:547-575`) | Set an explicit root before running file workflows |
| Fs sandbox | Absolute paths and `..` work as usual | `NativeCtx` denies absolute/empty paths and `..` components, then confines `realpath` results under the root; I/O and invalid bytes are `native`, oversized reads are `limit`, escapes are `denied`, and `native_fault_code()` keeps known prefixes (`mxcore/core/native_ctx.mojo:14-56`, `mxcore/core/natives.mojo:59-100`, `mxcore/core/fault.mojo:91-95`) | Expect `denied` for escapes, not `path` |
| Host roots | `mxrun` always uses the current directory | `mxrun --root DIR` builds the `NativeCtx`; the task runner passes a per-task `NativeCtx(base)` (`tools/mxrun.mojo:44-45`, `tools/mxrun.mojo:305-321`, `tests/task_runner.mojo:112`) | Pin a root for reproducible file tasks |
| Native `$in` | The payload is a live XML subtree | `INVOKE_STATIC` evaluates one expression to text and parses one XML document, or clones the `from` subtree; both become the tool's `$in`, nodes are charged once, and the document is serialized into `<invoke><in>...</in></invoke>` (`mxcore/core/ops_stmt.mojo`) | Tools receive an owned parsed `$in`; malformed input text faults `type`, and parsing keeps whitespace in core, actors and `mxrun` |
| Native `$out` | The tool returns a structured result value | Invokables write a fresh `$out`; drivers call `effect_result_from_out()` and `Machine.resume(EffectResult)` writes a scalar's canonical text at `into` or grafts a cloned tree there, with the final committed target checked against `max_output_bytes` on a cloned data candidate | Most shipped natives write scalar text, but `Json.parse` writes a tree; a graft replaces the live root contents in place, so existing data handles stay valid |
| JSON trees | Typed XML can be stringified as JSON | `jt` marks the type on every typed node and `jk` marks object keys; objects use `<_ jk='key' jt='type'>value</_>` children, arrays use `<item jt='type'>value</item>`, number lexemes are verbatim, `Json.parse` roots at `<json>`, and `Json.stringify` accepts any root with `jt` (`mxtree/json.mojo`) | Leaf values are inline on the child; a tree graft keeps the target tag, so stringify must not insist on `<json>` |
| JSON failures | Every bad JSON input has the same fault | Parser faults are `native` for duplicate keys, illegal controls, lone surrogates and invalid literals/numbers, `limit` for depth/node/source size; stringify strictly rejects unknown `jt`, unexpected attrs, container text, bad numbers/bools/null and string children (`mxtree/json.mojo`) | Output is compact, document-ordered, raw UTF-8 and byte-stable; `pixi run diff-json` in `mxtree` checks it against Python `json` |
| Actor ownership | An actor owns all its documents | Actor behavior/rules are cloned once at construction, then `Machine` compiles them into a pinned `Program`; delivery restarts in place and data is still aliased | Pass fresh or cloned data to `spawn()` |
| Lazy actor visibility | A declared lazy actor is in `Scheduler.actors` at boot | `boot_service()` registers an `ActorTemplate`; the actor appears in `actors` only after the first routed message activates it | Check `templates` for declared-but-inactive names |
| Lazy activation | Only host calls can activate lazy actors | `Scheduler.send_message()` activates lazy targets, so workflow `<SEND>` follows the same first-delivery path as host `send`/`ask` | Do not special-case workflow sends for lazy actors |
| Service boot caps | `ActorSpec.caps` narrows each spawned actor | Manifest validation checks actor caps against the service mask, but the first `boot_service()` layer passes only `image.allowed_caps` to `Scheduler`; per-actor masks are still design | Treat actor caps as validated metadata until per-actor narrowing lands |
| Endpoint namespaces | Arbitrary message targets can become endpoints | Actor, lazy template, and endpoint names are disjoint; `boot_service()` registers every declared endpoint and actor permission set | Unknown targets still fault `path`; undeclared endpoints cannot be used as targets |
| Endpoint permissions | Empty `allow-send` / `allow-receive` permits all | Empty lists deny all; actor-to-endpoint and endpoint-to-actor messages check the sender/recipient lists, except endpoint `type="fault"` replies | Grant names explicitly in the service declaration |
| Endpoint capabilities | `CAP_EXEC` gates same-host IPC | `CAP_IPC` gates `in-process` and `same-host`; `CAP_NET` gates `remote`; `CAP_ALL` includes `CAP_IPC` | Add `ipc` to service and endpoint caps for endpoint routing |
| Endpoint outbox | Endpoint delivery is direct actor mail delivery | `send_message()` appends a cloned envelope; `endpoint_messages()` emits it, removes `at-most-once`, and keeps `at-least-once` until `ack_endpoint(id)`; attempts increase on emit or `nack_endpoint(id)` | Hosts must ack at-least-once deliveries; pending host outbox rows replay on `Host.recover()` with best-effort scheduler ack |
| Same-host endpoint transport | Same-host delivery needs sockets inside `mxcore` | `same-host` with `transport="unix"` routes through `mx-http` AF_UNIX adapters; ingress ids are node-scoped by authenticated peer | Keep socket code in `mx-http` and register `unix:PATH` node URLs |
| Remote endpoint transport | A `remote` declaration is inert until a host adapter exists | `transport="http"` and `transport="https"` enter the outbox; other identifiers fault `denied: unsupported endpoint transport '...'` | `mxcore` still does no socket I/O; streaming adapters and durable scheduler delivery state remain open |
| XML paths | Paths can read attributes | Element traversal walks element children only; a final `@attr` step may read an attribute, while writes and control targets reject attribute paths (`mxcore/core/paths.mojo`) | Put workflow-readable state in child elements; use `@attr` only for read-only attribute access |
| `<SEND id>` | The schema allows it, so it is used | Validation accepts it, `do_send()` ignores it, and the scheduler mints message IDs | Let the scheduler mint IDs |
| `<SEND corr>` | It is path-validated, so it is evaluated | `corr` is copied as a literal string; no path syntax is enforced | Use a literal token; ask auto-reply echoes it |
| `<SEND into>` / `<REPLY>` | They are compatibility surfaces | Both are removed: `into` is an unknown attribute and `REPLY` is an unknown tag; scheduler asks reply automatically from `$out` | Use `Scheduler.ask()` or a `<message>` handler |
| Message payload | Payload can be an XML subtree | Core renders the expression with `Value.canonical()` into text; actors materialize text or `<payload><tree>...` into `$in` (`mxcore/actors.mojo`) | `$msg` is headers only; payload is `$in` |
| `<NUM>` | Every numeric literal is `INT` | `NUM` is classified by literal form: `INT` or `FLOAT` (`mxcore/core/ops_expr.mojo:50-55`) | Use `.` or an exponent to request `FLOAT` |
| `CHAR` | A numeric code can produce any text | `CHAR` yields one codepoint of TEXT and faults `type` for codes outside the XML-legal scalar range (`mxcore/core/ops_expr.mojo:77-87`) | Use integer codepoints; 0, surrogates and `U+FFFE`/`U+FFFF` fault |
| `COUNT default` | The default is TEXT like `GET default` | `COUNT` returns an `INT` parsed from the default (`mxcore/core/ops_expr.mojo:106-112`) | Use an integer literal default |
| `COPY as` | `as` renames the destination | `as` renames the cloned source root before it is appended (`mxcore/core/ops_stmt.mojo:132-144`) | Expect a renamed clone, not a renamed target |
| Mixed arithmetic | `ADD`/`SUB`/`MUL` stay `INT` until overflow | any `FLOAT` operand promotes to `Float64`; `DIV`/`MOD` remain `INT`-only (`mxcore/core/ops_expr.mojo:79-110`) | Do not use `DIV` or `MOD` with `FLOAT` |
| `<QUOT>` | It is integer division | both operands become `Float64`; zero divisors and non-finite results fault (`mxcore/core/ops_expr.mojo:111-116`, `mxcore/core/numbers.mojo:221-226`) | Use for true division, including repeating decimals |
| Float text | Input spelling is preserved | canonical text is `String(Float64(...))` (`mxcore/core/numbers.mojo:192-194`) | Compare canonical text, not input spelling |
| `EQ`/`NE` and ordering | Mixed numbers always coerce lossily | `EQ`/`NE` use exact `INT`/`FLOAT` comparison; ordered compares promote to `Float64` (`mxcore/core/ops_expr.mojo:117-158`) | Exact equality is after promotion, not textual |
| Status values | Core and actor status integers mean the same thing | Core has `RUNNING/DONE/FAULTED/EFFECT/SUSPENDED/ABORTED` (`mxcore/core/common.mojo`); actors have `IDLE/BUSY/FAILED` (`mxcore/actors.mojo:12-14`) with overlapping numbers | Never compare raw ints across enums |
| FSM transitions | Status can be assigned directly | Every change goes through `Machine.move()` and `status_allows()` over a `List[Int]` successor bitmask table (`mxcore/core/fault.mojo`, `mxcore/core/registry.mojo:321-334`) | Illegal transitions raise `state`; do not set `machine.status` from host code |
| `StepResult` | It is the effect object | `StepResult` only carries a status kind (`mxcore/core/registry.mojo:109-131`); the `Effect` and `Fault` are stored on the machine | Inspect `machine.pending_effect` or `machine.fault` after a step |
| Fuel | It is wall-clock time or a timer | `charge()` subtracts work units and raises a detailed `budget:` error when short; each step and expression eval charges | Fuel is deterministic work accounting |
| `Machine.run(fuel)` | Fuel persists across calls | `run()` overwrites `self.fuel` with `max_steps` and resumes a `SUSPENDED` machine (`mxcore/core/machine.mojo:294-307`) | Pass the intended budget every call |
| Budget faults | A budget exception is a typed flag | `step()` catches the low-level `budget:` error, stores `machine.fault.code == "budget"` and moves to `SUSPENDED`; actors use `machine.is_suspended()` (`mxcore/core/machine.mojo:239-251`) | Keep the `budget:` prefix stable in low-level errors, but never parse it in the scheduler |
| Failure status | Every exception marks the machine `FAILED` | Program faults become `FAULTED` (or `SUSPENDED` for budget) with `machine.fault`; host misuse still raises and does not imply a program fault | At actor level, trust `actor_status`; at core level, inspect `machine.status` and `machine.fault` |
| `resume(EffectResult)` | The scheduler always writes a result | The single result path writes only when `into` is non-empty; scalars use canonical text, trees are grafted atomically, and the final committed target subtree is checked against `max_output_bytes` before live mutation (`mxcore/core/machine.mojo`) | No `into` means the result is discarded; scheduler `<SEND>` resumes empty and `<INVOKE_STATIC into>` gets the driver's `$out`-derived `EffectResult` |
| Named effect parts | `EffectResult.parts` changes resume behavior | When `parts` is non-empty, `Machine.resume` ignores the legacy single value/tree and applies every named part to a cloned `$out`/data candidate, checking each committed target against `max_output_bytes` before swapping the live roots; a failing part leaves both documents unchanged (`mxcore/core/machine.mojo`) | Part names are absolute targets (for example `into`, `$out/found`); they do not use the pending `into`. Use `from_value`/`from_tree` for the legacy single-target path |
| Fault subcodes | Every fault has a subcode | `Fault.subcode` defaults empty; `with_subcode()` and `db_error_to_fault` carry structured DB subcodes (`conflict`, `transient`, ...), and scheduler DB completions apply them | Treat empty subcode as "no classification"; compare `fault.code` first |
| `resume_fault()` | Effect failure always faults the actor | The host can resume an effect with a classified fault; catchable codes go to `TRY/CATCH`, others go to `FAULTED` (`mxcore/core/machine.mojo`) | Tool failure can be caught in-workflow without skipping the fault classification path |
| Delivery | `<inbox>` attributes are the API | Delivery calls `Machine.set_scope()` with a cloned `$in` and a child-materialized `$msg`; no inbox is written into scratch (`mxcore/actors.mojo`) | Read `$msg/type`, `$msg/id`, `$msg/corr`, `$msg/reply-to`, and payload via `$in` |
| Mailbox identity | Duplicate IDs behave the same everywhere | Mailbox ignores duplicate IDs; scheduler rejects them globally (`mxcore/actors.mojo:347-356`) | Route through `Scheduler` for global checks |
| Sequencing | Any envelope with no `seq` is fine | Scheduler assigns missing `seq` per `from>to` pair (`mxcore/actors.mojo:347-369`); direct mailbox enqueue parses `seq` and expects it | Do not call `Mailbox.enqueue()` directly |
| Ready queue | Preemption is a pause with no bookkeeping | A preempted actor is requeued at the tail (`mxcore/actors.mojo:476-479`); no new message is delivered while it is `BUSY` (`mxcore/actors.mojo:388-391`) | Frames survive preemption; mailbox delivery resumes later |
| Effects per turn | More effects just take longer | More than 8 effects in one turn faults the actor and sends a `limit` fault reply for an ask (`mxcore/actors.mojo`) | Split long send chains across turns |
| Unsupported effects | Scheduler routes every effect | Only request tags in the scheduler effect-handler table are routed; the shipped rows are `<message>` and `<invoke>` (`mxcore/actors.mojo`). An unroutable target, full mailbox, native failure, or denied capability faults only the sending actor | Add a scheduler handler row before adding new core effect statements; asks get exactly one typed fault reply |
| Completion | There is a distinct `DONE` actor status | `finish_actor()` sends any terminal ask reply and sets `ACTOR_IDLE`; no `ACTOR_DONE` constant remains | Check machine data, not actor status, for “finished” |
| Durability | Inbox survives restart | Scheduler, mailboxes and machine state are in-memory only (`mxcore/actors.mojo:288-300`) | No redelivery or recovery after process restart |
| Graph mode | Graph workflows need a flag | `Program` compilation infers `graph_mode` from named node declarations (`mxcore/core/program.mojo:52`) | Adding a node declaration changes execution mode |
| Hot edit | Editing swaps a whole machine | `edit()` swaps a validated `Program`, remaps frames by stable key then positional fallback, and rejects only unresolved active frames (`mxcore/core/edit.mojo`, `mxcore/core/machine.mojo`) | Data already written is not rolled back |
| DB effects | DB access is a native or inline I/O | `<db>` parks like other effects; the scheduler queues it in `db_pending` and the host drains it with `drive_db_with` via `DbExecutor` `submit`/`poll` | Keep DB I/O out of `invoke()`; a new DB op also needs a dispatch row |
| DB write rollback | `TRY/CATCH` undoes a failed branch | A committed DB effect is immediately durable. A later workflow fault never rolls it back | Use `EXPECT_REV`; write explicit compensation, not transactional assumptions |
| Direct DB runs | `mxrun` has durable replay | A bare direct run has no intent journal, no replay, and writes no `mx_txn`; `EXPECT_REV` is required | Treat direct DB writes as ephemeral execution with durable transactions |
| `mx_meta` naming | One `mx_meta` table | Document `mx_meta`/`mx_log`/`mx_txn`/`mx_lease` live in `<service>_<dbschema>`; host durability tables stay in the host namespace and include a key/value `mx_meta` | Always qualify names; boot rejects a service schema equal to the host schema |
| `SCAN` end | An empty `next` marks the end | `next` is omitted when `more=false` | Check `<more>`, not an empty string |
| Worker DB order | Worker mode changes only latency | Cross-actor interleaving is unspecified in `worker` mode; `inline` is the deterministic mode | Assert invariants, not interleavings, in worker tests |

### 0.3 Five rules that prevent most surprises

1. **Clone for ownership, copy for aliasing.** XMLform handles are cheap aliases
   (`mxtree/xmlform.mojo`); only `clone()` creates a new tree.
2. **The actor message API is `$in` and `$msg`.** `$msg` is child-materialized
   headers; text and tree payloads are cloned into `$in`.
3. **Do not compare raw status integers across layers.** Core and actor status
   constants overlap numerically but mean different things.
4. **An effect is a parked machine, not a running task.** Core stops at
   `STATUS_EFFECT` until someone calls `resume(EffectResult)`. Budget
   exhaustion is the other parked state: `STATUS_SUSPENDED` resumes on the next
   `run()` with fresh fuel.
5. **The actor runtime is a local cooperative loop.** It is not a transport, a
   thread pool, a journal or a supervisor.

---

## 1. XMLform: handles, arenas and why aliasing matters

### 1.1 A handle is not a tree

`XMLform` is an `ArcPointer[XMLArena]` plus a node id
(`mxtree/xmlform.mojo`). A parse creates one arena that owns the
source string and keeps it alive (`mxtree/xmlform.mojo:1541-1551`).

Consequences:

- `XMLform.copy()` copies the pointer and id, so both handles mutate the same
  node.
- `XMLform.clone()` copies the subtree into a new arena
  (`mxtree/xmlform.mojo`).
- Iteration, `children()`, and `iter()` cover ELEMENT children only; TEXT nodes
  are skipped and yielded handles still alias the arena.
- `sameNode()` asks “same arena and same id?”; it does not ask “same tags and
  text?” (`mxtree/xmlform.mojo`).
- `position()` reports parsed line/column only when the arena offset exists
  (`mxtree/xmlform.mojo`). API-created and cloned nodes should not be
  assumed to carry source positions.

### 1.2 The stored-text invariant

Every text write enters the arena through `XMLArena._store()`
(`mxtree/xmlform.mojo`), and the parser checks its source bytes with the
same classifier before building nodes (`mxtree/xmlform.mojo`). Both
reject raw controls other than TAB/LF/CR, malformed UTF-8, UTF-8 encodings of
surrogates and `U+FFFE`/`U+FFFF`. `_store()` raises `type:` errors; the parser
reports the same violations with position-tagged errors. `valid_text()` exposes
that classifier for native inputs
(`mxtree/xmlform.mojo`). The invariant is that stored text serializes
and reparses without changing value.

Whitespace is a separate parse policy: `Limits.keep_whitespace` defaults to
`False`, so programs and rules drop whitespace-only TEXT runs. `parse_data_xml()`
uses `data_limits()` with `keep_whitespace=True`, so data documents keep them
(`mxtree/xmlform.mojo:87-92`, `mxtree/xmlform.mojo:1449`).

### 1.3 Paths address children, never attributes

Core data access walks element children by tag name and optional index:

- `get_path()` loops over `cur.children()` and compares child tags
  (`mxcore/core/paths.mojo:117-131`).
- `plan_write()` / `set_path()` create or select child elements and write their
  text (`mxcore/core/paths.mojo:134-166`).

Attributes remain accessible through XMLform methods such as `getAttribute()`
and `setAttribute()` (`mxtree/xmlform.mojo`), but they are outside the
workflow path language. Actor delivery no longer duplicates envelope fields into
scratch: raw `<message>` attributes remain transport metadata, while workflows
read the child-materialized `$msg` document.

### 1.4 What `Machine` and `Actor` actually own

`Machine.__init__`:

- compiles the supplied program/rules into one `Program`;
- owns that `Program` through `ArcPointer[Program]`;
- handle-copies the data.

So a caller that keeps the original data handle can still mutate the machine’s
state through the shared arena. This is intentional for cheap in-process
interpreters, but it breaks the illusion of encapsulated state.

`Actor.__init__` adds another layer:

1. clone the supplied program once;
2. optionally set `workflow/@entry` on that clone;
3. clone the rules;
4. construct a `Machine`, which compiles that behavior into a pinned `Program`;
5. keep a mailbox and actor-level status.

`Machine.restart()` reuses the pinned program; `Machine.edit()` swaps in a new
validated `Program` and bumps the generation.

`Actor.data()` sounds like a snapshot, but it returns
`self.machine.data.copy()` (`mxcore/actors.mojo:284-285`), which aliases the
same arena. `Scheduler.actor_data()` passes that handle through
(`mxcore/actors.mojo:459-460`).

**Safe pattern:** parse fresh data for each actor, or pass `data.clone()` when
the caller must not share state. Call `clone()` again if an observed value must
be frozen.

---

## 2. The core machine: steps, fuel, statuses and effects

### 2.1 Machine state

`Machine` holds an `ArcPointer[Program]`, data, a frame stack, output, counters,
fuel, status, `Fault`, pending effect, call depth and limits
(`mxcore/core/machine.mojo`). `Program` owns the cloned program/rules docs,
their bindings, nodes, entry, graph mode and rule definitions
(`mxcore/core/program.mojo`); `MachineLimits` supplies fuel, call-depth and
output defaults (`mxcore/core/common.mojo`).

The important mental model is:

```text
program: validated, cloned Program version
data:    aliased document that handlers mutate
stack:   exact continuation, including graph/call/loop frames
fuel:    mutable work budget for this run call
status:  RUNNING | DONE | FAULTED | EFFECT | SUSPENDED | ABORTED
fault:   structured code/message/node/step for the last program fault
effect:  parked request plus result path, scope id, and program generation
```

A call frame has its own scratch root plus fresh `$msg` and `$out`. Scalar `ARG`
expressions are written as text-only children named after the argument. `CALL
in="path"` clones the selected subtree into the callee's `$in` and charges the
cloned node count; `ARG tree` is rejected. `RETURN` writes the callee's `$out`,
and `CALL into` grafts it at the caller target only when it was written
(`mxcore/core/ops_stmt.mojo`).

Every status change goes through `Machine.move(to)`. `mxcore/core/fault.mojo`
holds the allowed-successor table (`List[Int]` bitmasks) and `status_allows()`;
illegal host-driven transitions raise `state`. `SUSPENDED` normally resumes with
`run()`, but an explicit host action such as a failed `edit()` may fault it.

### 2.2 One step, not one statement equals one complete operation

`step()`:

1. refuses to step from `EFFECT`, `FAULTED` or `ABORTED` (host misuse raises);
2. resumes a `SUSPENDED` machine by moving it back to `RUNNING`;
3. marks `DONE` if the stack is empty;
4. charges one unit of fuel and increments `steps`;
5. saves the current frame, advances the cursor, then dispatches the current statement;
6. applies the returned signal through `Machine.control()`, or restores the saved frame and records the fault if the handler raises.

Expression evaluation charges another unit each time, which is why fuel is
work-based rather than statement-count-based. `COPY` additionally charges the
source node count once before appending the clone.

Low-level helpers still raise detailed `code: message` errors. `step()` catches
program faults once, stores `Fault{code, message, node, step}` in
`machine.fault`, and moves to `FAULTED`; `budget` instead moves to `SUSPENDED`.
Invoke-boundary codes are `type` for malformed payload, `native` for tool/id or
I/O failure, `limit` for oversized reads and `denied` for a defensive capability
mismatch or Fs sandbox escape; scheduler-produced `native`, `limit` and
`denied` fault the actor, while validation-time capability failures are `static`.
Native failures
are labeled with `native_fault_code()`: known `code:` prefixes are preserved and
unclassified messages become `native` (`mxcore/core/fault.mojo:69-95`,
`mxcore/actors.mojo:572-575`). `TRY/CATCH` catches only `{type, arith,
path, native, user}`; `rule`, `depth`, `budget`, `limit`, `state`, `static` and
`denied` propagate. `resume_fault()` follows the same table for effect failures.
Host misuse (step on a parked machine, resume without an effect, illegal `move`)
still raises. At actor level, `run_slice()` maps `FAULTED`/`ABORTED` to
`ACTOR_FAILED` and `SUSPENDED` to preemption.

### 2.3 `run()` is a loop with a fresh budget

`run(max_steps)` assigns `self.fuel = max_steps`, resumes a `SUSPENDED` machine,
and loops while the status is `RUNNING`. It does not accumulate fuel across
calls, returns nothing, and stops silently on `EFFECT`, `SUSPENDED`, `FAULTED`
or `ABORTED`. Callers must inspect `status`, `pending_effect` and `fault`.

This matters in actors: every slice calls `Machine.run(budget)`, so each slice
gets a fresh budget.

### 2.4 Fuel and budget faults

`charge(n)` checks `self.fuel < n`, then subtracts `n`. Running out still raises
a detailed error:

```text
budget: fuel exhausted
```

`step()` catches that low-level error and records `machine.fault.code ==
"budget"` while moving the machine to `SUSPENDED`. The machine stays on a step
boundary and its frames are preserved; `Actor.run_slice()` checks
`machine.is_suspended()` and `Scheduler` decides that this means “requeue”, not
“fail”. A path expression containing the word `budget` can no longer be
misclassified as preemption.

### 2.5 `Effect`: the parked request

`Effect` is a small record with a request document and an `into` path.
`yield_effect()`:

1. requires a running machine;
2. optionally validates `into` as a path;
3. stores `Effect(request, into)` in `pending_effect`;
4. moves the machine to `STATUS_EFFECT` through `move()`.

`StepResult.effect()` merely tests the status kind. The actual request lives on
the machine.

`resume(result: EffectResult)`:

1. requires `STATUS_EFFECT` and a pending effect;
2. copies `into`; with no target, checks `result.canonical()` against
   `limits.max_output_bytes`;
3. if `into` is non-empty, clones the target root, applies the scalar text or
   tree graft to that candidate, checks the final committed target subtree's
   canonical bytes, then copies the candidate's root contents into the live root;
4. clears the pending effect and moves back to `RUNNING`.

An oversized final target faults `limit` before live mutation. A tree graft keeps
the target tag, clears target attributes, and copies the result root's attributes,
direct text and ELEMENT children. A limit or path failure leaves `machine.data`
and `pending_effect` unchanged; on success `replace_root_contents()` copies the
candidate's root contents into the existing live data root, so handles taken
before the resume remain valid for both scalar and tree results.
`resume_fault(code, message)` is the unchanged failure path.

So an effect is not a callback and not an async task. It is a saved continuation
plus a request. Nothing happens until a driver inspects the request and resumes
the machine.

The shipped request tags are `<message>`, `<invoke>`, and `<db>`. DB statements
compile to `<db>`, carrying a typed document request; it is still a saved
continuation, not inline I/O: the driver submits it, the executor runs one
transaction, and the driver polls the completion before resuming the machine.
`Host` drives it inline through `Scheduler.drive_db_with`; bare direct runs have
no journal.

### 2.6 The two status enums overlap

Core:

| Value | Constant | Meaning |
|---|---|---|
| 0 | `STATUS_RUNNING` | executable |
| 1 | `STATUS_DONE` | stack empty |
| 2 | `STATUS_FAULTED` | classified program fault (`STATUS_FAILED` alias) |
| 3 | `STATUS_EFFECT` | parked on effect |
| 4 | `STATUS_SUSPENDED` | budget exhausted at a step boundary |
| 5 | `STATUS_ABORTED` | terminal runtime abort |

Source: `mxcore/core/common.mojo`.

Actors:

| Value | Constant | Meaning |
|---|---|---|
| 0 | `ACTOR_IDLE` | no active turn |
| 1 | `ACTOR_BUSY` | active turn |
| 3 | `ACTOR_FAILED` | terminal actor failure |

Source: `mxcore/actors.mojo:12-14`. Value 2 is intentionally unused.

`ACTOR_IDLE=0` numerically equals `STATUS_RUNNING=0`; `ACTOR_FAILED=3`
numerically equals `STATUS_EFFECT=3`. Treat these as different types by
discipline; the language does not enforce it.

### 2.7 Graph mode and hot edit are inferred, not declared

`Program` compilation sets `graph_mode` when `make_nodes()` finds named node
declarations (`mxcore/core/program.mojo:34-36`); machine initialization then
enters the entry node, otherwise it pushes a root block frame. Adding a `<start>`, `<node>`, `<decision>` or
`<end>` declaration is therefore a semantic change, not just metadata.

`edit()` clones the replacement program into a new `Program`, validates it,
remaps live frame ids by bind-time stable keys first (`id:` or compact subtree
fingerprint, with duplicate ordinals preserved), falls back to unchanged
positional addresses, patches graph frames by node name and active target, and
rejects the edit only when no identity rule resolves an active frame
(`mxcore/core/edit.mojo`, `mxcore/core/machine.mojo`). An insertion before an
id-less cursor therefore does not re-run the already executed statement. Data
mutations already performed are not rolled back.

### 2.8 Four value kinds and checked `Float64`

`Value` now carries `TEXT`, `INT`, `FLOAT` and `BOOL`; the XML document still
stores text, so types are assigned by expression evaluation, not by storage
(`mxcore/core/numbers.mojo:31-76`). `COUNT` yields an `INT` child count,
including an `INT` parsed from an explicit `default`
(`mxcore/core/ops_expr.mojo:106-112`), while `COPY`, `APPEND` and `REMOVE`
mutate the document without creating a tree-valued `Value`
(`mxcore/core/ops_expr.mojo`, `mxcore/core/ops_stmt.mojo`). `COPY as="tag"`
renames the cloned root before appending it (`mxcore/core/ops_stmt.mojo:132-144`).
`CHAR` evaluates one integer codepoint to single-codepoint `TEXT`; 0,
surrogates, `U+FFFE`/`U+FFFF` and codes above `U+10FFFF` fault `type`
(`mxcore/core/ops_expr.mojo:77-87`). `NUM` is classified at validation and evaluation:
integer-looking text yields `INT`, while `.` and exponent forms yield `FLOAT`
(`mxcore/core/ops_expr.mojo:50-55`).

`ADD`, `SUB` and `MUL` promote any `FLOAT` operand to `Float64`; all-`INT`
operands stay checked 64-bit `INT`. `DIV` and `MOD` call `as_int()` and therefore
reject `FLOAT` operands (`mxcore/core/ops_expr.mojo:79-110`). `<QUOT>` is the true
division operation: both operands become `Float64`, a zero divisor raises
`arith: division by zero`, and a non-finite result raises
`arith: non-finite float` (`mxcore/core/numbers.mojo:221-226`, `mxcore/core/ops_expr.mojo:111-116`).

`TO_FLOAT`, `FLOOR`, `CEIL`, `ROUND` and `TRUNC` are handled by one conversion
dispatcher: `TO_FLOAT` uses `as_float()`, while the other four convert through
`float_to_int()` and raise `arith: float outside INT range` when the result is
outside the signed 64-bit range (`mxcore/core/numbers.mojo:229-246`, `mxcore/core/ops_expr.mojo:183-187`).

`EQ`/`NE` compare `INT` and `FLOAT` exactly through `compare_int_float()` and
`numbers_equal()` (`mxcore/core/numbers.mojo:264-291`, `mxcore/core/ops_expr.mojo:143-151`).
Ordered comparisons promote both operands to `Float64`, so large `INT` values
can lose precision there (`mxcore/core/ops_expr.mojo:117-141`). Canonical float text
comes from `String(Float64(...))` via `canonical_float()`, which also rejects
`nan` and `inf` (`mxcore/core/numbers.mojo:187-194`). This means input spelling such as
`007`, `1.` or `1e+00` is not preserved in output.

---

## 3. Actor runtime: what the scheduler is really doing

### 3.1 Three layers of state

| State holder | Fields that matter | Source |
|---|---|---|
| `Mailbox` | capacity, `MailboxPolicy`, ready list, pending by sender, expected by sender, seen ids, size | `mxcore/actors.mojo:117-124` |
| `Actor` | name, cloned program, optional rules, machine, mailbox, actor status, fault text | `mxcore/actors.mojo:231-238` |
| `Scheduler` | actor table, ready queue, dedupe flags, head, per-pair seqs, global ids, id counter, budget, turns, one `effect_result`, effect-handler table, native ctx | `mxcore/actors.mojo:288-300`, `mxcore/actors.mojo:371` |

The `Machine` underneath each actor has its own status and pending effect. That
is a fourth state machine, and it is the one users usually forget.

Both `Scheduler` constructors initialize `native_ctx = NativeCtx(".")`, and
`set_native_ctx()` replaces it with a copy (`mxcore/actors.mojo:390`,
`mxcore/actors.mojo:414-418`). `NativeCtx` holds a canonical `realpath` root,
the `root + "/"` prefix used for confinement, and a read cap of 16 MiB by
default (`mxcore/core/native_ctx.mojo:4-12`).

### 3.2 Envelope lifecycle

`validate_message()` checks root tag, allowed attributes, required non-empty
`id`/`from`/`to`/`type`, positive `seq`, and at most one `<payload>` child
(`mxcore/actors.mojo:42-74`).

`make_message()` creates a new XMLform document with text payload
(`mxcore/actors.mojo:77-97`). `message_payload()` returns that text or an empty
string (`mxcore/actors.mojo:100-104`).

`Scheduler.send_message()`:

1. handle-copies the message;
2. mints `mN` if `id` is absent;
3. validates the envelope;
4. rejects duplicate IDs globally;
5. rejects unknown recipients;
6. assigns missing `seq` per `from>to` pair (`mxcore/actors.mojo:360-366`);
7. enqueues into the recipient mailbox;
8. marks the recipient ready.

Source: `mxcore/actors.mojo:347-369`.

**Shipped quirks:**

- IDs are unique only inside one scheduler (`mxcore/actors.mojo:298`,
  `mxcore/actors.mojo:347-356`). There is no persisted high-water mark.
- Direct `send_message()` does not fill `from`; only the effect route does
  (`mxcore/actors.mojo:427-428`).
- `send_message()` handle-copies the original envelope. Mutating the original
  XMLform after routing can mutate the queued message because XMLform copy
  aliases the arena.

### 3.3 Mailbox ordering is per sender, not global

`Mailbox.enqueue()`:

- ignores duplicate IDs (`mxcore/actors.mojo:154-156`);
- parses `seq` and ignores stale values (`mxcore/actors.mojo:157-163`);
- applies capacity policy (`mxcore/actors.mojo:164-169`);
- puts the next expected message into `ready` and drains contiguous messages
  from `pending` (`mxcore/actors.mojo:170-180`);
- `drain()` scans pending messages for the exact expected sequence number
  (`mxcore/actors.mojo:135-150`).

Capacity counts both ready and pending messages. `drop_oldest` drops only from
`ready`, never from `pending` (`mxcore/actors.mojo:164-169`). Unknown policy
strings raise at construction (`mxcore/actors.mojo:34-39`). The `block` policy
in `docs/DESIGN.md` §9 is design-only.

`tests/test_actors.mojo:119-155` pins the gap-draining and full-mailbox behavior.

### 3.4 Delivery sets unit scopes

`Scheduler.deliver_next()` only delivers to `ACTOR_IDLE` actors with a ready
message. `Actor.deliver()` calls `Machine.restart()` only when the current
machine is `DONE`, then calls `Machine.set_scope()` with a cloned `$in` and a
child-materialized `$msg`, and sets `ACTOR_BUSY`. The compiled program generation
is unchanged across deliveries.

`$msg` contains `id`, `from`, `to`, `type`, optional `corr` and `seq`, and the
`reply-to` / `in-reply-to` ask headers as child elements. It never contains a
payload child. Text payloads become `<in>text</in>`; tree payloads clone the
`<tree>` root into `$in`. Repeated delivery does not write into long-lived
scratch or grow its node count.

The practical API is:

```xml
<GET path="$msg/type"/>
<GET path="$msg/id"/>
<GET path="$in"/>
```

There is no attribute path syntax in core, and `inbox/*` no longer has a special
alias.

### 3.5 The scheduler turn loop

`Scheduler.run(max_turns)` loops until no ready actor remains or the turn cap is
reached (`mxcore/actors.mojo:465-498`). For each turn it:

1. pops the next ready actor;
2. delivers one message if the actor is idle;
3. skips actors that did not become busy;
4. runs one bounded machine slice;
5. requeues and ends the turn on preemption;
6. checks effect scope/generation, then handles a pending effect in the same turn;
7. leaves failed actors failed;
8. on a terminal turn, sends at most one ask reply from `$out` or a typed fault payload;
9. returns the actor to idle.

Source: `mxcore/actors.mojo:465-498`.

The ready queue is FIFO with dedupe (`mxcore/actors.mojo:331-345`). There is one
worker, no thread creation, no priority and no transport.

### 3.6 Effect routing happens inside the sender’s turn

When a machine is parked on an effect, `Scheduler.run()`:

1. copies the pending request out of the actor machine;
2. rejects a stale scope id or program generation as a `state` fault;
3. faults the actor after 8 effects in one turn;
4. looks up `x_tag(request)` in the scheduler effect-handler table, whose shipped
   rows are `message` and `invoke`;
5. the `<message>` handler fills missing `from` with the actor name, routes via
   `send_message()` (which mints IDs and assigns `seq`), and resumes the sender
   with an empty scalar `EffectResult` only after routing succeeds;
6. the `<invoke>` handler parses the integer `id`, checks
   `Scheduler.allowed_caps`, parses the XML `$in`, calls the compiled-in
   invokable with that `$in`, a fresh `$out`, and a copy of `Scheduler.native_ctx`,
   converts `$out` with `effect_result_from_out()`, records the request/result
   pair in `effect_log`, and resumes the sender;
7. continues the same turn.

The scheduler still exposes `set_effect_result(EffectResult)`, but `<message>`
no longer consumes that fixture. `<invoke>` resumes with the driver's `$out`-derived
result. Both use `resume_actor(name, EffectResult)`; `resume_actor_xml` is gone.

For `<message>`, the recipient becomes ready immediately, but it does not run
until the scheduler later pops it. The sender keeps running immediately. There
is no global order guarantee across actors A → B → C. For `<invoke>`, no mailbox
is involved: the sender resumes only after the tool returns.

DESIGN §19 adds a `<db>` row to the same table, but a DB effect may not complete
in the sender's turn. The scheduler needs a waiting-on-effect state, a completion
queue drained between steps, and the `submit`/`poll` interface even when the
executor is inline. Cross-actor interleaving is unspecified in `worker` mode;
`inline` remains the deterministic mode for replay and trace tests.

Fs natives resolve every path through that `NativeCtx`: absolute, empty and `..`
paths are denied up front, and `realpath` of the candidate (or of the parent for
writes) must stay under the root, so symlink escapes are denied too. `Fs.read`
returns `limit` above `max_read_bytes` and `native` for I/O errors or bytes that
fail `valid_text()`; `Fs.write` fails on denied paths and I/O errors, while
`Fs.exists` reports false for a missing path and raises on a denied one
(`mxcore/core/native_ctx.mojo:14-56`, `mxcore/core/natives.mojo:59-100`).

`MAX_EFFECTS_PER_TURN` is 8 (`mxcore/actors.mojo:19`). A chain of more than 8
effects in a single actor turn faults the sender; it does not dead-letter the
message.

### 3.7 Unsupported effects are not generic I/O

Only request tags present in the scheduler effect-handler table are understood;
the shipped table has `<message>` and `<invoke>`. A core `CALL` effect, for
example, is not routed by this scheduler; it faults the actor with
`unsupported effect request`. An unroutable target (unknown actor, duplicate id
or full mailbox) faults only the sender because `send_message()` is caught
inside the message handler. For `<invoke>`, a malformed id/payload or a failing
tool produces `native` or `type` fault text on the sending actor; a capability
mismatch or Fs escape produces `denied`, and an oversized read produces `limit`.
That text is prefixed with `native_fault_code(message)`, which preserves known
codes and defaults unclassified errors to `native`
(`mxcore/core/fault.mojo:91-95`, `mxcore/actors.mojo:572-575`). Adding a new core
effect statement therefore requires both a core handler and a scheduler handler
row. The DB effect in DESIGN §19 is the next planned row, together with the
waiting-on-effect scheduler state it needs.

### 3.8 Preemption is cooperative and frame-preserving

`run_actor_slice()` runs the machine with the scheduler’s budget
(`mxcore/actors.mojo:396-398`). Budget exhaustion leaves the core machine
`SUSPENDED`; `run_slice()` checks `machine.is_suspended()`, returns `True`, then
the actor is requeued at the tail (`mxcore/actors.mojo:477-479`). Program faults
leave the machine `FAULTED` with `machine.fault.code`, and `run_slice()` sets
`ACTOR_FAILED`; no error text is parsed.

Because `deliver_next()` only delivers to idle actors
(`mxcore/actors.mojo:388-391`), a preempted actor keeps its current inbox and
continuation; it does not consume another mailbox message mid-turn.

`tests/test_actors.mojo:163-178` pins a loop that survives several small budgets.

### 3.9 Completion and failure

`finish_actor()` clears inbox children and sets `ACTOR_IDLE`
(`mxcore/actors.mojo:410-413`). There is no `ACTOR_DONE` constant
(`mxcore/actors.mojo:12-14`). “Finished” is observed from the actor’s data, not
from an actor status transition to `DONE`.

`fail_actor()` sets fault text and `ACTOR_FAILED`
(`mxcore/actors.mojo:415-418`). The scheduler leaves failed actors alone
(`mxcore/actors.mojo:492-494`). There is no restart, backoff, dead-letter
document or supervisor in this runtime.

`deliver()` itself does not check `ACTOR_FAILED`; it only restarts a machine if
the machine is `DONE` (`mxcore/actors.mojo:263-267`). Direct calls on failed
actors can therefore create confusing state. Use `Scheduler` APIs instead.

---

## 4. Fuel and `Effect`, stated plainly

### 4.1 Fuel

Fuel is a deterministic reduction budget. It is not time, not a deadline and
not a cancellation token.

- `Machine.fuel` defaults to 100000 through `MachineLimits`.
- `Machine.run(max_steps)` replaces it every call and resumes `SUSPENDED`.
- Each statement step charges 1.
- Each expression evaluation charges 1.
- `INVOKE_STATIC` charges the `$in` node count once after parsing or cloning, then
  yields the effect; the native call itself has no interpreter steps.
- Running out raises a low-level `budget: fuel exhausted` error; `step()`
  classifies it into `machine.fault.code == "budget"` and `SUSPENDED`.

In actors, this becomes preemption: check `machine.is_suspended()`, requeue the
actor and run it again later (`mxcore/actors.mojo:477-479`).

### 4.2 `Effect`

An `Effect` is a saved suspension record: “here is a request document, and
optionally a path where the reply should be written”
(`mxcore/core/registry.mojo:86-95`). It represents work the pure interpreter refuses to
perform itself.

The lifecycle is:

```text
handler calls yield_effect(request, into)
    │
    ├─ request.handle-copied into Effect
    ├─ pending_effect stored on Machine
    └─ Machine.move(STATUS_EFFECT)
            │
scheduler inspects pending_effect.request and performs the impure action
            │
             ├─ <message> ─► scheduler calls Machine.resume(EffectResult)
             │                 │
             │                 └─ if into is non-empty: set_path(data, into, canonical text)
             └─ <invoke> ──► scheduler calls Machine.resume(EffectResult)
                               │
                               └─ if into is non-empty: scalar text via set_path,
                                  tree via atomic graft on a cloned data candidate
             │
             ├─ clear pending_effect
             └─ Machine.move(STATUS_RUNNING)
```

Source: `mxcore/core/machine.mojo`.

For `<SEND>`, core builds a `<message>` with `to`, `type`, optional literal
`corr`, and a canonical text `<payload>` child. `into` is removed, so the yield
carries an empty result path. The actor scheduler routes the message and resumes
with an empty scalar `EffectResult`; no fixture value is written anywhere.

Actor asks are a scheduler feature, not a core statement. `Scheduler.ask()`
sets `reply-to` on the request. On a terminal turn the scheduler sends one reply
to `reply-to`, echoes `corr` (or the request id when absent), sets
`in-reply-to` to the request id, and grafts `$out` or a typed `<fault>` payload
into `<payload>`. Unknown/failed actors, full mailboxes, effect-limit breaches,
budget/limit faults, capability failures, and native failures produce a `fault`
reply. Replies never carry `reply-to`, so they cannot loop.

For `<INVOKE_STATIC>`, core evaluates one expression to canonical text and parses
it as one XML document, or clones a `from` subtree; either document becomes the
tool's `$in`, nodes are charged once, and the effect is `<invoke id name>` with an
`<in>` child. The integer `id` is resolved from `InvokableTable.bind(name)` during
validation; `name` is debug metadata. The scheduler parses `$in`, checks
capabilities, calls the compiled-in tool with `$in`, a fresh `$out`, and its
`NativeCtx`, converts `$out` with `effect_result_from_out()`, records the effect,
and resumes with `resume()`. Most shipped natives write scalar text to `$out`, so
their result is opaque canonical XML text; `Json.parse` and custom tools may write
a tree, which is grafted at `into` and path-readable. On failure, the driver
classifies the message with `native_fault_code()`; a direct host driver such as
`mxrun` passes that code to `resume_fault()`, so `denied` and `limit` survive and
everything else becomes `native` (`tools/mxrun.mojo:213-218`).

In-process, same-host UDS, and remote HTTP endpoint routing are live through the
scheduler outbox; non-HTTP remote adapters (host-boundary adapters for remote non-HTTP/HTTPS transports, protocol TBD) and journaled effect results still need
a persisted result source.

### 4.3 JSON natives (Phase 7)

`mxtree/json.mojo` holds `parse_json()` and `stringify_json()`, exposed as
the `Json.parse` and `Json.stringify` invokables (`CAP_PURE`). They are slots 8
and 9 in the `mxrun` native pack (`tools/mxrun.mojo:179-191`); ids are
pack-order dependent, so programs should call them by name.

`Json.parse` reads raw JSON from `<text>` in `$in` and grafts a typed tree into
`into`: every typed node carries `jt`, every object member carries `jk` as
`<_ jk='key' jt='type'>value</_>`, arrays use `<item jt='type'>value</item>`, and
number lexemes are kept verbatim. The mxtree API root is `<json>`; the mxcore
target tag is kept. `Json.stringify` validates the whole `$in` root and writes
compact, document-ordered, raw UTF-8 JSON text.

Parser failures are `native` for duplicate object keys, raw control characters,
lone surrogates and invalid literals or numbers, and `limit` for JSON depth and
source-size limits. XMLform node/pool limit messages surface as `native`, and
escaped control characters fault `type` at the arena boundary. The stringifier
rejects unknown `jt`, unexpected attributes, non-whitespace direct text on
containers, invalid number lexemes, a bool other than `true`/`false`, a non-empty
null and string child elements. Output is byte-stable; the unit suite, golden
`json_roundtrip` case and `messages_json` task pin the round trip.

A workflow supplies a subtree with `<INVOKE_STATIC from="path" .../>`: core
clones that subtree, charges its nodes once, and serializes it as `$in` instead
of evaluating an expression child.
`from` and the expression are mutually exclusive (`E?` in the grammar), and
invoke payload parsing uses the data whitespace policy (`keep_whitespace=True`)
consistently in `ops_stmt`, actors and `mxrun`.

---

## 5. Common traps and safe patterns

| Trap | Why it bites | Do this instead |
|---|---|---|
| Passing a reused data handle to `spawn()` | `Machine` only handle-copies data | Pass fresh data or `data.clone()` |
| Storing raw controls, invalid UTF-8, surrogates or `U+FFFE`/`U+FFFF` in text | `_store()` and the parser both reject them | Rely on the invariant; validate native bytes before storing |
| Expecting whitespace-only TEXT in program/rule sources | Default limits drop those runs; data parses keep them | Use `parse_data_xml()` for data and `CHAR` to emit whitespace |
| Passing an out-of-range code to `CHAR` | Invalid codes fault `type` before the arena is touched | Use XML-legal scalar integers |
| Reading `inbox/@type` from a workflow | Core paths never address attributes, and `inbox/*` is no longer delivery state | Read `$msg/type` |
| Expecting delivery to write into scratch | Delivery sets `$in`/`$msg` scopes instead | Clone observed data when you need a snapshot |
| Comparing `actor_status()` to `STATUS_EFFECT` | Both are `3`, but they are different enums | Compare against `ACTOR_*` constants only |
| Calling `Machine.step()` after an effect | It raises `state`; host misuse is not a program fault | Resume first, then step |
| Calling `Machine.run()` and assuming it returned a result | It returns nothing and stops on effect/fault | Inspect `status`, `pending_effect` and `fault` |
| Parsing error text to detect budget preemption | Program faults are classified in `step()` | Check `machine.is_suspended()` or `machine.fault.code == "budget"` |
| Setting `machine.status` directly | It bypasses the FSM successor table | Call `machine.move(to)` |
| Reusing `Machine` fuel across `run()` calls | Each `run()` overwrites fuel | Pass the full intended budget each call |
| Direct `Mailbox.enqueue()` without `seq` | It parses `seq` and expects one (`mxcore/actors.mojo:157-158`) | Use `Scheduler.send_message()` |
| Direct `send_message()` without `from` | Scheduler does not fill it there | Set `from`, or route from an effect |
| Assuming a `corr` path resolves | `corr` is copied literally; there is no path syntax | Use a literal correlation token or `Scheduler.ask()` |
| Assuming `<SEND id="...">` is honored | `do_send()` ignores `id` | Let the scheduler mint `mN` |
| Expecting an automatic reply from `SEND` | Only `ask()` sets `reply-to`; `SEND` is fire-and-forget and resumes empty | Use `ask()` for correlated replies |
| Building a nested XML payload for `SEND` | Message payload is canonical text | Use a canonical XML document string; `INVOKE_STATIC` parses that string into a real XMLform `$in` |
| Expecting `INVOKE_STATIC name` at runtime | The request also carries integer `id`; dispatch is by id | Treat `name` as validation/debug metadata and keep the registry frozen |
| Expecting a structured invoke result from shipped natives | Most shipped natives write scalar canonical text to `$out`; `Json.parse` writes a tree that is grafted and path-readable | For the other natives, parse the text with `XMLform.parse()` in the host, or write a tree to `$out` from a custom tool |
| Expecting `Json.stringify` to require a `<json>` root | It accepts any root with `jt`, because a graft keeps the target tag | Build or graft typed XML under any path and stringify that element |
| Treating JSON text as part of the XML tree | `Json.parse` stores decoded, typed XML with verbatim number lexemes; `Json.stringify` emits compact document-ordered text | Compare emitted bytes, not source whitespace or key order from the host |
| Expecting a tree resume to invalidate data handles | `resume()` grafts on a cloned candidate, then replaces the live root contents in place | Existing handles stay valid; scalar resumes also keep the aliased document |
| Trusting host paths in Fs natives | `NativeCtx` denies absolute/`..` paths and symlink escapes with `denied` | Set a root with `set_native_ctx()` or `mxrun --root DIR` |
| Treating every Fs failure as `native` | Missing/invalid bytes are `native`, oversized reads are `limit`, escapes are `denied` | Classify tool messages with `native_fault_code()` |
| Building a chain of >8 effects in one turn | Actor faults with a `limit` fault reply for asks | Spread work over turns or raise the limit deliberately |
| Adding a core effect without scheduler routing | Actor faults on unsupported requests | Add routing and resume semantics together |
| Holding an observed `actor_data()` handle forever | It aliases live actor state | `clone()` it when you need a snapshot |
| Expecting restart recovery | All runtime state is in memory | Add journal/snapshot support first |

---

## 6. Shipped, design-only and open gaps

### Shipped

- XMLform aliasing handles and explicit `clone()`.
- Central stored-text invariant with `keep_whitespace=True` for data and the
  default `False` for programs/rules.
- Registry-validated L0 interpreter with typed values, rules and effects.
- Root-aware `$in` / `$out` / `$msg` scopes, `CALL in`, result-only `RETURN`, and
  static rejection of `ARG tree`, `REPLY` and `SEND into`.
- Table-driven frame rules and explicit `Machine.control()` for statement signals.
- Named-node graph workflows with `<next>` and `<decision>`.
- `Machine.edit()` frame revalidation for running programs.
- Deterministic fuel accounting and resumable effect suspension.
- Explicit core FSM and structured program faults on `machine.fault`.
- `<SEND>` as a fire-and-forget local effect statement; `SEND into` is removed.
- `<INVOKE_STATIC>` with compile-time invokable binding, capability checks, an
  integer-bound `<invoke>` effect, one `EffectResult` resume path derived from
  native `$out`, and either an expression input or `from='path'`: scalar text for
  most shipped natives, atomic tree grafts for `Json.parse` and custom tools.
- `Json.parse` and `Json.stringify` as `CAP_PURE` natives (ids 8 and 9) with a
  typed `jt`/`jk` XML encoding, strict validation and byte-stable compact output;
  `pixi run diff-json` in `mxtree` checks them against Python `json`.
- Structured data operations: `COUNT` with an `INT` default, `FOREACH` with an
  entry snapshot, deep-cloning `COPY as` root renaming, and `APPEND` / `REMOVE`
  subtree mutation.
- `CHAR` for XML-legal single-codepoint TEXT.
- String expressions and `SPLIT`: codepoint-based `LEN` / `SUBSTR` /
  `INDEX_OF`, UTF-8 `UPPER` / `LOWER` / `TRIM` / `REPLACE`, and repeated
  `<item>` output under a static path.
- `FAIL` plus table-driven `TRY` / `CATCH` / `FINALLY` frames with `err/code`,
  `err/message`, `err/detail`, `err/line`, `err/col`, and `err/tag` written
  into data; `CATCH code="*"` catches only the catchable set.
- Message envelopes, bounded mailboxes, per-pair FIFO ordering and duplicate
  handling.
- Literal `SEND corr`, scheduler asks with `reply-to`, and one auto-reply per ask
  over the existing `<message>` effect route.
- Actors with cloned behavior, aliased data and per-actor machines.
- Single-worker scheduler with FIFO ready queue, bounded turns, preemption and
  effect routing for `<message>` and `<invoke>` requests via a tag-keyed handler
  table; invoke request/result pairs are recorded in `effect_log`.
- Validated enum-like mailbox policies and sender-only isolation for full
  mailboxes, unknown recipients and malformed effect requests.
- `NativeCtx`-confined Fs natives with `denied` / `native` / `limit` fault split,
  `Scheduler.set_native_ctx()`, `mxrun --root DIR` and per-task roots.
- Durable host message lifecycle: `mx_inbox` receipt/status/correlation rows,
  duplicate replies from `mx_replies`, definitive `401` / `400` / `404` / `503`
  / `500` ingest failures, transactional outbox claim with
  `pending -> in_progress -> sent | failed -> dead`, per-item transport exception
  isolation with backoff and dead letters, ack retry without resend, pending and
  completed effect records, recovery replay of unfinished inbox rows and due
  outbox rows, and persisted state for synchronous invoke.

### Design-only

- Service manifests, actor numeric ids, supervisor fields and supervision
  trees (`docs/DESIGN.md` §8).
- `<RECEIVE>`, `<SPAWN>`, `<STOP>`, and full journaled delivery
  (`docs/DESIGN.md` §8-§10).
- Transport adapters and UI triggers (`docs/DESIGN.md` §8.5, §14 M6).
- Multi-worker scheduling, pinning and work stealing (`docs/DESIGN.md` §8.4).
- Mailbox `block` backpressure (`docs/DESIGN.md` §9).
- Non-HTTP remote endpoint transports (host-boundary adapters for remote non-HTTP/HTTPS protocols, TBD; outside `mxcore`) and durable transport-backed request/response correlation
  (`docs/DESIGN.md` §8.2); same-host UDS and remote HTTP are shipped.
- Activation/passivation lifecycle, durable mailboxes, durable instance records,
  leases, and revival by a later driver (`docs/DESIGN.md` §17).
- Database/document storage (`docs/DESIGN.md` §19): the `db` effect,
  `GET_DOCUMENT`/`PUT_DOCUMENT`/`SCAN`/`TXN`, the document-store trait and
  `mxdb-pg` layer, `CAP_DB_READ`/`CAP_DB_WRITE`, namespaced per-service DDL, and
  boot create/verify/migrate/seed. Shipped: schema unification, mxtree
  pure DDL/catalog/migration/`DocStore` contracts, and the reserved
  `CAP_DB_*` bits, `Fault.subcode`, named `EffectPart`s, `mxdb-pg`
  `PostgresDocStore` read/txn hardened (replay/tombstone settle, `mx_*`
  guard, cap, prune; fake+real smoke), namespaced `boot_db_schema` wired into
  `mxhost`, inline host execution of parked `<db>` effects, static
  `SCHEMA`/`DOC` declaration checks, transitive `<xrule effects>` validation,
  and direct `mxrun --db-service` execution with no journal/replay. Core
  derives `(service, instance, message_id, effect_seq)` idempotency keys and
  passes them to `mxdb-pg`, which canonicalizes the request hash; real-PG tests
  cover key replay, key/hash conflict, host replay after commit but before
  inbox ack, and direct execution. Seed/migration boot, durable DB-effect journaling, and the worker
  executor remain open. The `mxdb-pg`-side outside-check reference/crash-window
  matrix is landed; mxcore consumption is pending an `mxdb-pg` rev bump.

### Open gaps worth remembering

- Core and actor status enums overlap numerically.
- Host misuse can still raise out of actor code and leave the actor `FAILED`
  without a core `FAULTED` transition; program faults no longer do this.
- Raw `<message>` attributes are transport metadata; path-visible delivery state is only `$in` / `$msg`.
- `corr` and `SEND id` are not fully dynamic/honored.
- Most shipped `INVOKE_STATIC` natives return opaque scalar text; `Json.parse`
  is the shipped native that builds a tree, and its result is grafted at `into`.
- Actor data access returns aliases, not snapshots.
- `run(max_turns)` can stop silently when the cap is reached.
- Failed actors are terminal; there is no dead-letter document.
- Actor lifecycle is not durable instance activation; host receipts and snapshots do not restore the in-memory mailbox, frame stack, pending effect, or reply guard. See `docs/DESIGN.md` §17.
- Host durability is at-least-once: Postgres and the in-memory scheduler are not in one transaction. Scoped ids, outbox dedupe keys, and saved replies provide idempotency, not exactly-once external side effects.
- DB access is shipped inline only: effects park and execute through `DocStoreExecutor`, but there is no worker executor, durable DB-effect journal, seed/migration boot, or full static schema/doc validation at load.

---

## 7. Evidence map

| Claim | Fastest evidence |
|---|---|
| XMLform handles alias arenas | `mxtree/xmlform.mojo` |
| Stored-text invariant and `valid_text()` | `mxtree/xmlform.mojo:198` (`valid_text`), `mxtree/xmlform.mojo:374` (`_store`), parser validator in `mxtree/xmlform.mojo`, `mxtree/tests/test_xmlform.mojo` |
| Data keeps whitespace; programs/rules drop it | `mxtree/xmlform.mojo:87-92`, `mxtree/xmlform.mojo:1449` |
| Core compiles one `Program` but copies the data handle | `mxcore/core/machine.mojo:33-72`, `mxcore/core/program.mojo:39` |
| Registry rows drive validation, binding and dispatch | `mxcore/core/registry.mojo:147-287`, `mxcore/core/grammar.mojo:201-263` |
| Host-side ops can be registered before compilation | `tests/test_core.mojo:65-75`, `tests/test_core.mojo:781-793` |
| Fuel is charged per step/eval and can be replenished by `run()` | `mxcore/core/machine.mojo:252-307` |
| FSM successors, `Fault` and status bitmasks | `mxcore/core/fault.mojo`, `tests/test_core.mojo` |
| Program faults are stored on the machine | `mxcore/core/machine.mojo`, `tests/golden_runner.mojo` |
| Frame rules and explicit control | `mxcore/core/frames.mojo`, `mxcore/core/machine.mojo:357-541`, `tests/test_core.mojo:796-840` |
| Effects park the machine and resume into a path | `mxcore/core/registry.mojo`, `mxcore/core/machine.mojo` |
| `<SEND>` yields a text-payload message with no `into` | `mxcore/core/ops_stmt.mojo` |
| `<INVOKE_STATIC>` binds a compile-time tool, passes `$in`, and yields an integer-bound `<invoke>` | `mxcore/core/invokables.mojo`, `mxcore/core/checks.mojo`, `mxcore/core/ops_stmt.mojo`, `tests/test_core.mojo` |
| `resume(EffectResult)` writes scalar text or grafts a tree with a final committed-target limit check | `mxcore/core/machine.mojo`, `tests/test_core.mojo` |
| Tree grafts keep the target tag, clear attributes, copy result content, and replace live root contents in place | `mxcore/core/paths.mojo`, `mxcore/core/machine.mojo`, `tests/test_core.mojo` |
| `Json.parse` / `Json.stringify` use ids 8/9, typed `jt`/`jk` trees and strict validation | `mxtree/json.mojo`, `mxcore/core/natives.mojo`, `tools/mxrun.mojo`, `tests/test_core.mojo`, `tests/golden/json_roundtrip.golden` |
| JSON differential round-trip and accept/reject agreement | `mxtree/tests/json_diff_test.py`, `mxtree/tests/json_diff_runner.mojo`, `mxtree/pixi.toml` |
| Capability masks use `CAP_PURE|CAP_READ|CAP_WRITE|CAP_EXEC|CAP_IPC|CAP_NET` | `mxcore/core/invokables.mojo`, `mxcore/core/registry.mojo`, `mxcore/actors.mojo` |
| In-process endpoints use a permission-checked outbox with host ack/retry | `mxcore/actors.mojo`, `mxcore/service_boot.mojo`, `tests/test_actors.mojo`, `tests/services/endpoints/` |
| Same-host `unix` endpoints use the same outbox through the UDS host adapter, including two-host ask/reply | `mxcore/actors.mojo`, `mxcore/host.mojo`, `mx_http/`, `tests/test_host.mojo` |
| Remote HTTP endpoints use the same outbox through the trait-based host adapter | `mxcore/actors.mojo`, `mxcore/host.mojo`, `mx_http/`, `tests/test_actors.mojo`, `tests/test_host.mojo` |
| Scheduler passes a `NativeCtx` to every invoke | `mxcore/actors.mojo:371-418`, `mxcore/actors.mojo:547-575`, `mxcore/core/invokables.mojo:75` |
| Fs paths are confined and faults keep their codes | `mxcore/core/native_ctx.mojo:14-56`, `mxcore/core/natives.mojo:59-100`, `mxcore/core/fault.mojo:69-95`, `tests/test_core.mojo:1342-1389` |
| `--root` and per-task native roots | `tools/mxrun.mojo:44-45`, `tools/mxrun.mojo:305-321`, `tests/task_runner.mojo:112` |
| `FLOAT` is checked `Float64` with canonical text | `mxcore/core/numbers.mojo:31-76`, `mxcore/core/numbers.mojo:187-226` |
| `NUM` form decides `INT` vs `FLOAT` | `mxcore/core/ops_expr.mojo:50-55` |
| `CHAR`, `COUNT default` and `COPY as` | `mxcore/core/ops_expr.mojo:77-112`, `mxcore/core/ops_stmt.mojo:132-144`, `tests/test_core.mojo:1045-1088` |
| Mixed arithmetic, `QUOT`, conversions and equality | `mxcore/core/ops_expr.mojo:79-187`, `tests/test_core.mojo` |
| Actor statuses overlap core statuses | `mxcore/core/common.mojo:78-84`, `mxcore/actors.mojo:12-14` |
| Delivery sets cloned `$in` and child-materialized `$msg` scopes | `mxcore/actors.mojo`, `tests/test_actors.mojo` |
| Scheduler routes `<message>` and `<invoke>` via a tag-keyed handler table; messages resume empty and invokes call a compiled-in tool | `mxcore/actors.mojo`, `tests/test_actors.mojo` |
| Invoke effect log records request/result pairs | `mxcore/actors.mojo`, `tests/test_actors.mojo` |
| Mailbox policy is enum-like and validated at construction | `mxcore/actors.mojo:24-39`, `mxcore/actors.mojo:117-169`, `tests/test_actors.mojo` |
| Mailbox ordering and capacity behavior | `mxcore/actors.mojo:117-180`, `tests/test_actors.mojo:119-155` |
| Preemption preserves progress | `tests/test_actors.mojo:163-178` |
| `SEND` effect/resume contract | `tests/test_core.mojo`, `tests/test_actors.mojo` |
| `INVOKE_STATIC` happy path, type fault, unknown name and budget loop | `tests/golden/MANIFEST`, `tests/test_core.mojo` |
| Pure-invoke determinism, mutation isolation, native fault isolation | `tests/test_actors.mojo`, `tests/golden/invoke_happy.golden` |
| End-to-end actor flow | `examples/actor_demo.mojo`, `tests/test_actors.mojo` |

## Settled implementation decisions

- Durable decisions live here, in `docs/DESIGN.md` §16, and in `docs/IMPLEMENTATION_ROADMAP.md`.
- `Value` remains scalar-only. Structured trees travel only through `EffectResult`; `INVOKE_STATIC` and custom tools use compile-time `InvokableTable` dispatch, never runtime method-name lookup.
- Typed JSON uses `jt`/`jk`; the naive JSON-to-XML shape mapping was rejected. JSON output is compact, document-ordered, and byte-stable.
- Program-built text is strictly validated; process/tool byte output sanitizes with a visible marker by default; `Fs.read` faults on non-text input.
- Tree grafts are atomic: clone a candidate, clear target attributes, copy result attributes/text/children, keep the target tag, check final committed bytes, then replace live root contents. `TRY`/`CATCH` does not roll back already-performed effects.
- Registry dispatch uses thin function values; hot edit remaps live frames by stable key (`id:` or fingerprint) before positional address. Golden diffs are the drift gate.
- Held-out task descriptions, inputs, and expectations are durable; dialect syntax is disposable. The task corpus is committed without interpreter programs or `refinterp.py`.

When changing core semantics, update the code, tests, `docs/LANGUAGE.md` §4 and
this document together. Actor changes also update `docs/ACTORS.md` and
`docs/DESIGN.md` §8-§9. If a statement here and a test disagree, the test is the
current contract and this document is stale.

## Step-4 boot crash + two-phase + seeds (mxdb-pg)

`mxhost --migrate-only` (phase A `migrate_db_schema`) then `mxhost --readiness` (phase B `readiness`, never auto-migrates); `mxhost`/`mxrun` `<data>`→`apply_seed`. `mxdb-pg` `migrate_db_schema_with_old`. One txn + `pg_advisory_xact_lock`. Crash `during boot migration/seed` + `during recovery replay`: `MX_CRASH_BEFORE_COMMIT_SENT`/`MX_CRASH_AFTER_COMMIT_SENT`, `_recover_ready`, `pool.recover_failed`; before-commit nothing persists; after-commit reopen + `mx_meta`/`mx_seed` match + `apply_seed` noop + `mx_txn` replay; no double-apply; seeds exempt `mx_txn`. `mx_seed` not auto-dropped.
`mxhost --migrate-plan`: old=`read_installed_schema` `mx_meta.schema_xml`, new=`image`; `migration_plan`.

## Service runtime wiring

**Code/tests win; current shipped behavior is above.** No code is changed by this documentation merge.

### Boundary

- **`mxcore` / `mx-lang` owns the document contract**: `<message>` envelopes, effects (`<message>`, `<invoke>`, `<db>`), permissions, endpoint declarations, in-process/endpoint outbox semantics, `EffectSink`/`DbExecutor`, and `mxlang` resume. Core is **pure, document-only, deterministic**: parks on one `Effect`, resumes `EffectResult`, performs **no I/O**, no sockets, no clock, no randomness, no threads. **Current `mxlang`; planned standalone `mx-lang`, no movement.**
- **Host owns impurity**: sockets, TLS, HTTP clients/servers, threads, timers, secrets, **Postgres** connectivity, pools, real transport retries, restart durability. `mxcore.Host`, `mx-http`, `mxhost`, `mxrun`, `mxdb-pg`, `mxpersist`, `DocStore`, `DBStore`, `DurableStore`. `mxcore` has no socket or Postgres code.
- **One scheduler turn has one owning thread.** HTTP workers / transport threads enqueue; they do **not** mutate `Scheduler`. `mx-http` hands envelopes to thread-safe ingress; owner calls `send_message`/`ask`; outbox keyed by `corr` + id; `mxhost`. (mxdb-pg `src.durable` + `mxcore.Host`.)

### Shipped service wiring

- `mxcore.service_manifest` `<service>`, `<actor>`, `<endpoint>`, `<dbschema>`, `<data>`, `<xrules>`, `<workflow>`, `ActorSpec`, `BehaviorSpec`, `EndpointRegistry`. `mxcore.service_loader` `ServiceImage`, `load_service_image`; `mxcore.service_boot` `boot_service`; `mxcore.behavior_select`.
- `mxcore.service_boot` copies endpoints→routes + `register_permissions`, `register_db_grants`, `register_durability`, eager/lazy. **`durability`/`restart`/`activation` shipped** (see current code/tests; not merely advisory anymore).
- Endpoint `kind`, `transport`, `target`, `caps`, `delivery`, `failure`; remote requires `CAP_NET`; in-process/same-host `CAP_IPC`. `mxcore` `EndpointRoute`.
- **In-process endpoint routing shipped**: `send_message`, `endpoint_messages`, `ack_endpoint`, `nack_endpoint`, `drop_endpoint`.
- **`same-host` + `transport="unix"` shipped** over `mx-http` AF_UNIX UDS. **remote `mxhost` `--node`,`--token`,`MX_NODE`, `mx-http` `CompositeHttp`, `mxdb-pg` durable remote actor spec (`mxdb-pg/docs/REMOTE_ACTORS.md`); no general discovery/heartbeat/remote actor registry.**
- **Fixed `<message>` attrs**: `id`,`from`,`to`,`type`,`corr`,`seq`,`ts`,`reply-to`,`in-reply-to`, zero/one `<payload>`. `SEND id` accepted but ignored; `SEND into` removed; `ts` metadata until ordering defined. `mxhost` adds peer scoping.
- `mxcore` `<message>`, `mxlang` `Effect`, `EffectResult`, `EffectPart`, `mxcore.db_dispatch`, `mxcore.db_runtime`, `mxcore.Host`; `mxdb-pg`. **No `mxwork`.**
- `mxhost`, `mxrun`, `mxhost --migrate-only`, `--readiness`, `--migrate-plan`, `<data>`, `<dbschema>`, `mxrun --migrate-only`, `mxrun --db-service`.

### Transport + admission plumbing

- Workflows should not learn sockets. Envelope stable; method/path/header/body in payload. Example remote `<message type="http.request">` payload `<request method="GET" path="/v1/items">...`.
- Manifest doesn't own transport. `Scheduler.send_message` validates permission + enqueues endpoint outbox; host drains, builds HTTP, performs, `reply_message`, `ask_message`, `ack_endpoint`, `nack_endpoint`, typed fault reply.
- Secrets/host auth in host config; not service XML or envelope. Stable transport-neutral errors: network timeout, connection refused, TLS failure, HTTP status, malformed response → typed fault or retry per `failure`.
- **No HTTP through `INVOKE_STATIC`.** `InvokableTable` compile-time whitelist + caps, not runtime transport registry. **`mxrun` effect resolver is single-workflow CLI, not service transport.**
- `CAP_NET` inbound + still `allow-receive`; transport admission not permission escalation.
- Inbound admin/host config vs `<endpoint direction="in">` open; **fixed `<message>` attr set unchanged**. `corr`, one terminal reply `in-reply-to`. `mxcore.Host` `/v1/actors/<name>/messages`,`/invoke`,`/health`.

### Remote absence + delivery

- Declared remote means **allowed attempt through host adapter**, not liveness at boot. No fabricated liveness.
- Transient absence → retry same stable id per `failure`; terminal → one typed fault to `corr`/`reply-to`; optional dead-letter full envelope + attempts. `mxcore.Host`, `mxdb-pg` outbox.
- **Global ids separate from per-pair `seq`.** `mxcore.Host` `reserve_durable_id`, `MX_NODE`; `mxdb-pg` global ids. `seq` ordering/gap detection, not idempotency key.
- Current `Scheduler` duplicate suppression process-local; durable `mx_inbox`/`mx_outbox` + `mxcore.Host`.

### Durable records + exactly-once honesty

- `mxdb-pg`; `mxdb-pg.docs.REMOTE_ACTORS`; `mxdb-pg.src.durable`.
- `mxdb-pg` `mx_inbox`,`mx_outbox`,`mx_txn`,`mx_lease`,`mx_log`,`mx_meta`,`mx_seed`, `mx_rev`, `request_hash`, `mx_meta.mx_lease`, `mxdb-pg`.
- Outbox: stable id, endpoint, target, envelope, attempts, next_attempt, `pending/in_progress/sent/failed/dead`; `mxdb-pg`. Inbox dedupe. Effect results recorded. Snapshots. Identity counters.
- Commit outgoing envelope + state in same host transaction before dispatch; `acked` only after success; retry same id. Crash replay not `acked`; replay effect results; ignore already-recorded inbox.
- **At-least-once + durable dedupe; NO exactly-once external effects from mailbox alone.** `mxcore` no double-apply `mxdb-pg`, no auto-drop.
- Real PG `mxcore pixi run test-pg-real`, `mxdb-pg`, `mxhost`, `MX_PG_TEST=1`, `_test`. Concurrent multi-node `mxhost` not fully proven.

### Still open (moved from old wiring note)

- Exact inbound declaration; concrete TLS/auth; retry/backoff/jitter/dead-letter per `failure`; global id format; remote discovery/grammar; non-HTTP remote; durable remote multi-node.
- `RECEIVE`, durable wait, approval, join, child workflow, timer; `mxlang` restrictions.
- `docs/DESIGN.md` §17 supervision; `mxcore.actors` restart not full supervision; `mxwork` no.
- **PARKED ingress `from` spoofing / peer binding.** `mxcore.Host.consume` authenticates peer but does not bind `message.from` to authenticated peer/local namespace. An authenticated peer can forge `from`. Before implementing choose semantic; add `tests/test_host.mojo` + scheduler tests.
- Fold shipped transport/durability/effect changes into `docs/LANGUAGE.md`,`docs/RUNTIME_INTERNALS.md`,`docs/ACTORS.md`,`docs/DESIGN.md`,`docs/IMPLEMENTATION_ROADMAP.md`; **do not recreate ``.** `git diff --check`.
