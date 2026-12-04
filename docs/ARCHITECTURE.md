# Architecture proposal: kernel, dialect, extension

**Status:** proposal for discussion. No code has been changed to match this
document yet.

## Objective

Split the current interpreter into independent, composable pieces so that:

- the execution kernel knows only generic tags, documents, tasks, handlers, and
  effects;
- the standard language (Workflow + XRules) is a dialect on top of that kernel;
- newer tags, such as database tags, arrive as extensions supplied by consumer
  modules;
- the workflow graph is expressed as generic `task` nodes whose `kind`
  attribute selects behavior;
- control structures such as `<IF>` become ordinary tag handlers that request
  block execution instead of constructing frame state directly.

---

## 1. The core reframe

Today `mxlang` entangles three independent things:

| Axis | What it is today | Problem |
|---|---|---|
| **Syntax/schema** | `OpSpec` rows + a string mini-grammar | Fine internally, but not a public extension contract |
| **Behavior** | Function pointers in `Registry` returning a wide `Signal` | Handlers can construct arbitrary control state |
| **Orchestration** | `Program(workflow, rules)`, graph mode inferred from `start/node/decision/end` | Hard-codes Workflow/XRules/graph into the kernel |

The target splits them:

```text
mxtree          data: XMLform, JSON, canonical XML
mxlang.kernel   execution: values, paths, faults, effects, frames, directives, registry
mxlang.std      language: the standard dialect (SET, IF, GET, workflow, xrules, task kinds)
mxlang.db       extension: GET_DOCUMENT, PUT_DOCUMENT, SCAN, REFERRERS, TXN, db effect
mxcore/host     effects: actors, services, persistence, I/O, transport
```

Dependency direction is always downward. The kernel never imports `std`, `db`,
or `mxcore`.

**The most important decision:** the kernel knows only generic tag, document,
task, and handler contracts. It does not know `workflow`, `xrules`, `start`,
`node`, `decision`, `end`, `IF`, or `GET_DOCUMENT`.

The shipped `mxlang` product still knows Workflow and XRules because it ships
the standard dialect. That knowledge lives in a dialect, not in the engine.

---

## 2. Workflow, XRules, and tags

Short answer:

- **Kernel: only tags and structural kinds.**
- **Standard dialect: Workflow and XRules are document kinds.**
- **User-facing language: yes, it knows them, but as registered kinds, not
  hard-coded names.**

A document must not be validated by hard-coded root checks such as:

```mojo
if x_tag(program) != "workflow":
    fail_static(program, "program root must be <workflow>")
```

Instead the dialect declares:

```text
DocumentKind "workflow"  -> root tag "workflow",  exports tasks,    selects entry
DocumentKind "xrules"    -> root tag "xrules",    exports callables
DocumentKind "service"   -> possible later
DocumentKind "agent"     -> possible later
```

That gives a generic `Document`, `Module`, and `Machine` without privileging
two names.

### What the kernel owns

```text
XMLform document handles and document ids
Value kinds and value conversion
Path read/write primitives ($in, $msg, $out, data)
Fault / Effect / EffectResult
Frame / Directive / StepResult / status table
Dialect, TagSpec, HandlerRef, Binding
schema-driven validation walker
step loop and frame interpreter
```

### What the kernel does not own

```text
"workflow", "xrules", "xrule"
"start", "node", "decision", "end"
"IF", "SET", "GET", "CALL", "RETURN"
"GET_DOCUMENT", "PUT_DOCUMENT", "SCAN", "REFERRERS", "TXN"
graph_mode
rule_params / rule effects
```

The engine knows tags, document kinds, task kinds, and handlers. The standard
dialect defines Workflow and XRules on top of that.

---

## 3. Program, module, workflow, xrules

A compiled execution bundle is still required, but `Program` should stop
meaning "one workflow plus optional xrules".

Today:

```mojo
Program(program: XMLform, rules: Optional[XMLform])
```

Replace it with:

```text
Document   = one validated document: kind, name, tree, binding, stable keys
Symbol     = a named callable or task exported by a document
Module     = dialect snapshot + documents + symbols + entry + version
Machine    = executes a Module at an entry point
```

`Program` as a public concept is retired or kept only as a compatibility
façade.

`Workflow` becomes a `DocumentKind` that exports tasks and chooses an entry.
`XRules` becomes a separate `DocumentKind` that exports callable symbols. A
module can contain:

```text
one or more workflows
zero or more libraries (xrules/rules)
zero or more extension documents
```

The entry is explicit or selected by policy, never inferred from "the program
tag".

### Recommended API shape

```mojo
var module = Module(
    documents = [workflow_doc, rules_doc],
    dialect = Dialect.standard().extend(DB()),
    entry = Entry(workflow="approval", task="start"),
)

var machine = Machine(module)
```

Convenience façade during migration:

```mojo
var machine = Machine.from_workflow(workflow_xml, libraries=[rules_xml])
```

So a compiled image is still needed, but not a privileged `program` concept.
The correct name is `Module` (or `Image`), and Workflow/XRules are documents
inside it.

---

## 4. Extension mechanism

Extensions are how new tags and handlers reach the language without changing
the kernel.

### 4.1 Extension trait

Conceptual shape, not final Mojo syntax:

```mojo
trait Extension:
    fn name(self) -> String
    fn version(self) -> Int
    fn install(mut self, mut b: DialectBuilder) raises
```

Consumer module example:

```mojo
struct DB(Movable):
    fn name(self) -> String:
        return "db"

    fn version(self) -> Int:
        return 1

    fn install(mut self, mut b: DialectBuilder) raises:
        b.add_stmt(GetDocumentHandler())
        b.add_stmt(PutDocumentHandler())
        b.add_stmt(ScanHandler())
        b.add_stmt(ReferrersHandler())
        b.add_stmt(TxnHandler())
        b.add_effect(DbEffectSpec())
```

Host composition:

```mojo
var dialect = Dialect.standard()
dialect.extend(DB())
dialect.extend(MyDomainTags())

var module = Module(documents, dialect^)
```

This is **explicit static linking**, not filesystem/plugin discovery. That
keeps the runtime deterministic and safe. Dynamic extension loading, if ever
needed, belongs in a host, not in the interpreter.

### 4.2 DialectBuilder

`DialectBuilder` is the single registration point. It should support:

```text
add_expr(spec, ExprHandler)
add_stmt(spec, TagHandler)
add_decl(spec, DeclHandler)
add_document(DocumentKind)
add_task_kind(name, TaskKindHandler)
add_frame(FrameRule)
add_effect(EffectKindSpec)
add_check(CheckHandler)
freeze() -> DialectSnapshot
```

Rules:

- Duplicate tag: hard startup error.
- Duplicate document kind / task kind / effect kind: hard startup error.
- Registration order is normalized before freeze so ids are deterministic.
- After freeze, the dialect is immutable and shared behind `ArcPointer`.
- Unknown tag at validation is a static error, never a runtime fallback.

### 4.3 How newer handlers are discovered

The language does not discover handlers by itself. The consumer links them:

```text
stdio host:  Dialect.standard()
db host:     Dialect.standard().extend(DB())
agent host:  Dialect.standard().extend(DB()).extend(AgentTags())
```

Documents declare what they require:

```xml
<workflow name="orders" version="1" requires="std/1 db/1">
```

The loader checks `requires` against installed dialect names and versions
before validation. Missing `db` gives:

```text
static: document requires dialect 'db/1', but this host has only 'std/1'
```

That is better than a generic "unknown tag `<GET_DOCUMENT>`".

### 4.4 Tag namespacing

Recommendation for v1:

- Keep flat uppercase code tags.
- Keep collision detection as a hard error.
- Use `requires` for clarity.
- Do not introduce XML namespaces; `mxtree` rejects them.
- If domains later collide, add an explicit prefix convention such as
  `DB_GET_DOCUMENT` or a `group` field in the spec. Do not make the kernel
  parse namespaces.

---

## 5. Handler traits and a generic step model

The current `Signal` struct is too wide and lets a handler construct arbitrary
frame state:

```mojo
struct Signal:
    kind, block, owner, doc, counter, end, var_name,
    local_data, caller_data, input_doc, into_path,
    value, target, result_path, result_written, has_value
```

A consumer extension can accidentally create invalid frames.

### 5.1 Replace `Signal` with a small `Directive` enum

Handlers describe intent; the kernel applies frames.

```mojo
enum Directive:
    Next
    Run(BlockRef)
    Loop(LoopSpec)
    Call(CallSpec)
    Try(TrySpec)
    Transition(TaskRef)
    Return(Value)
    Break
    Continue
    Halt
    Yield(EffectRequest, into: String)
```

Then the kernel has one table:

```text
Directive.Next        -> continue
Directive.Run         -> push block frame
Directive.Loop        -> push loop frame
Directive.Call        -> push call frame
Directive.Try         -> push try frame
Directive.Transition  -> set task frame target
Directive.Return      -> return/commit
Directive.Yield       -> park machine
```

This gives:

- a smaller handler surface;
- no handler-owned stack corruption;
- easier extension authoring;
- one place for control-flow reasoning;
- easy future directives (`Fork`, `Join`, `Wait`, `SubWorkflow`).

### 5.2 Traits

```mojo
trait TagHandler:
    fn spec(self) -> TagSpec
    fn check(self, node: XMLform, env: CheckCtx) raises
    fn step(self, ctx: MachineCtx, node: XMLform) raises -> Directive

trait ExprHandler:
    fn spec(self) -> TagSpec
    fn check(self, node: XMLform, env: CheckCtx) raises
    fn eval(self, ctx: MachineCtx, node: XMLform) raises -> Value

trait DeclHandler:
    fn spec(self) -> DeclSpec
    fn declare(self, node: XMLform, module: ModuleBuilder) raises

trait TaskKindHandler:
    fn name(self) -> String
    fn validate(self, task: XMLform, env: CheckCtx) raises
    fn on_enter(self, ctx: MachineCtx, task: XMLform) raises
    fn on_exhaust(self, ctx: MachineCtx, task: XMLform) raises

trait FrameHandler:
    fn exhausted(self) -> Directive
    fn on_control(self, ctl: Control) -> ControlAction

trait DocumentKind:
    fn root_tag(self) -> String
    fn validate(self, doc: XMLform, env: CheckCtx) raises
    fn declare(self, doc: XMLform, module: ModuleBuilder) raises
```

Important performance note:

> Traits are the authoring API. The registry resolves each tag to a dense op id
> or function pointer at load time. Do not do a boxed trait-object lookup per
> step.

If Mojo trait dispatch is too expensive or awkward, use a thin adapter:

```text
trait handler -> function pointer + handler id at registration
binding: interned tag id -> dense op id
step: dense array index -> function pointer
```

### 5.3 `<IF><BLOCK/></IF>`

Introduce `BLOCK` as a universal structural container.

The `IF` handler does not know about `THEN`/`ELSE` frame mechanics. It:

1. evaluates the condition,
2. chooses a block,
3. returns `Directive.Run(chosen_block)`.

Sketch:

```xml
<IF>
  <GT><GET path="total"/><NUM>100</NUM></GT>
  <BLOCK role="then">
    ...
  </BLOCK>
  <BLOCK role="else">
    ...
  </BLOCK>
</IF>
```

Then:

```text
IfHandler:
  condition = eval(child 0)
  if condition: return Run(block role="then")
  else:         return Run(block role="else") or Next
```

`WHILE` returns `Loop(block, condition)`. `TRY` returns `Try(body, catches,
finally)`. `TASK` runs a block. The generic engine only knows "run this block",
"loop this block", "call this symbol".

`THEN`, `ELSE`, `BODY` can remain as compatibility aliases during migration,
but the target model is `BLOCK` plus a `role` attribute.

This is the key simplification: **control structures become handlers that
return directives, not handlers that build frames.**

---

## 6. Generic workflow tasks with `kind`

Replace:

```xml
<workflow name="approval" version="1" entry="start">
  <start name="start">...</start>
  <decision name="route">...</decision>
  <node name="review">...</node>
  <end name="approve"/>
</workflow>
```

with:

```xml
<workflow name="approval" version="1" entry="start" requires="std/1">
  <task name="start" kind="start">
    <SET path="status"><TEXT>new</TEXT></SET>
    <next task="route"/>
  </task>

  <task name="route" kind="decision">
    <IF>
      <GT><GET path="total"/><NUM>100</NUM></GT>
      <BLOCK role="then"><next task="review"/></BLOCK>
      <BLOCK role="else"><next task="approve"/></BLOCK>
    </IF>
  </task>

  <task name="review" kind="task">
    <SET path="status"><TEXT>review</TEXT></SET>
    <next task="approve"/>
  </task>

  <task name="approve" kind="end"/>
</workflow>
```

### 6.1 Task kind registry

`kind` selects a `TaskKindHandler`:

| kind | Behavior |
|---|---|
| `start` | entry-eligible; normal body; outgoing transition |
| `task` | normal body; explicit or implicit next |
| `decision` | must transition; no fallthrough |
| `end` | terminal; no body |
| `wait` | extension: parks on an effect |
| `fork` / `join` | extension: concurrency |
| `subworkflow` | extension: calls a module |
| `block` | extension: pure grouping |

The kernel knows none of these names. The standard dialect registers `start`,
`task`, `decision`, `end`. An extension can register `wait`, `fork`, `join`,
etc.

### 6.2 Entry selection is a policy, not a kernel rule

`DocumentKind("workflow")` decides:

```text
if @entry exists: use it
else: first kind="start"
else: first task
else: error
```

This replaces `make_entry()` hard-coding `start`.

### 6.3 `next` becomes generic

`next` is a standard statement handler returning `Directive.Transition(task)`.
The current `_goto` logic that walks frames looking for `FR_GRAPH` becomes a
generic "find current task frame and set its target" operation. No `FR_GRAPH`
special case in the kernel; a task frame is just another registered frame kind.

### 6.4 Linear vs graph

Both are task lists:

- **Linear:** tasks execute in declaration order unless a `next` redirects.
- **Graph:** entry plus explicit transitions.

The difference is policy in the workflow `DocumentKind`/task kinds, not a
`graph_mode` bool in `Program`.

---

## 7. Target contracts

### 7.1 TagSpec

Instead of a string grammar as the public contract:

```mojo
struct TagSpec:
    tag: String
    class: TagClass        # Decl, Stmt, Expr, Clause, Block, Literal
    attrs: List[AttrSpec]
    children: List[ChildRule]
    check: CheckHandler
```

```mojo
struct ChildRule:
    kind: ChildKind        # Expr, Stmt, Block, Tag("THEN"), Task
    tag: String            # optional exact tag
    quantifier: One | Optional | Many
```

Keep the existing string grammar parser as a convenience for `std`, but
extensions should register structured rules directly.

### 7.2 Dialect snapshot

```mojo
struct DialectSnapshot:
    name: String
    version: Int
    tags: List[TagSpec]
    stmt_ops: Dict[Int, Int]     # interned tag id -> dense op id
    expr_ops: Dict[Int, Int]
    documents: Dict[String, DocumentKind]
    task_kinds: Dict[String, TaskKindHandler]
    effects: Dict[String, EffectKindSpec]
    checks: List[CheckHandler]
    invokables: InvokableTable
    allowed_caps: Int
```

`Module` holds `ArcPointer[DialectSnapshot]`. The dialect is frozen before
validation.

### 7.3 Module

```mojo
struct Module:
    dialect: ArcPointer[DialectSnapshot]
    documents: List[Document]
    symbols: SymbolTable
    entry: EntryPoint
    version: Int
```

```mojo
struct Document:
    kind: String
    name: String
    tree: XMLform
    binding: Binding
    stable_keys: Dict[Int, String]
```

`Machine(module)` or `Machine(module, entry)`.

---

## 8. Execution flow after the change

```text
1. Host builds Dialect from std + extensions.
2. Module parses documents, checks `requires`.
3. Each DocumentKind validates its root and walks registered tags.
4. DocumentKind declares symbols/tasks.
5. TaskKind validates task bodies and transition targets.
6. Module freezes bindings: interned tag id -> dense op id, task name -> task id.
7. Machine executes:
     task frame -> handler -> Directive -> kernel control table
     statement handler -> Directive -> kernel control table
     expression handler -> Value
     Yield -> machine parks with Effect
8. Host resolves Effect and calls machine.resume(...).
```

No per-step string lookup. No `if tag == "workflow"`. No DB code in the kernel.

---

## 9. Database tags and effects

Database tags are ordinary extension handlers that yield an effect:

```text
GetDocumentHandler.step(...)
    -> validate SCHEMA/DOC/KEY children
    -> build <db op="get" ...> request
    -> return Directive.Yield(request, into)
```

Core `mxlang` only needs:

```text
Effect
EffectResult
Directive.Yield
machine.resume / resume_fault
```

The host supplies a resolver:

```text
db resolver:     <db op="get">  -> DocStore    -> EffectResult
invoke resolver: <invoke>       -> Invokable   -> EffectResult
message resolver:<message>      -> host transport
```

This is already close to the current design. The change is formalizing
`EffectKindSpec` in the dialect so DB request validation can live in the DB
extension without the kernel knowing DB semantics.

Consequence: **`GET_DOCUMENT`, `PUT_DOCUMENT`, `SCAN`, `REFERRERS`, and `TXN`
belong in a separate `mxlang-db` extension package, not in `mxlang`.** That is
the cleanest proof that the extension mechanism works.

---

## 10. Migration plan

Do this incrementally, with proof gates. Do not big-bang.

### Phase 0: Freeze the design

- Write this architecture document.
- Inventory every hard-coded name in `mxlang/`.
- Record baseline: test results, step throughput, validation time, module load
  time.

### Phase 1: Introduce dialect/registry without changing behavior

- Add `Dialect`, `DialectBuilder`, `Extension`, `TagSpec`, `DocumentKind`.
- Move all current `builtin_registry` rows into `StdDialect`.
- Keep `builtin_registry()` as `Dialect.standard().freeze()`.
- All existing tests must pass unchanged.

### Phase 2: Handler traits and `Directive`

- Add `TagHandler`, `ExprHandler`, `DeclHandler`, `TaskKindHandler`.
- Add `Directive`.
- Migrate expressions first, then simple statements, then control statements.
- Keep a `Signal -> Directive` adapter during migration.
- Prove no semantic change with the existing test suite.

### Phase 3: Generic tasks and blocks

- Add `BLOCK`.
- Add `task kind="..."`.
- Move `start/node/decision/end` to `TaskKindHandler`s.
- Parse old graph tags as compatibility aliases:
  `<start>` -> `<task kind="start">`, etc.
- Move `next` to a standard transition handler.
- Remove `is_node_tag`, `make_nodes`, `make_entry`, `_finish_graph`, and
  `graph_mode` special cases.

### Phase 4: Module/Image

- Add `Document`, `Symbol`, `Module`.
- Make `Program` a façade over `Module`.
- Keep `Machine(program, rules)` working during migration.
- Add `Machine(module)` and `Machine.from_workflow(...)`.
- Move hot edit to module/document remapping.

### Phase 5: Extract DB extension

- Move DB tags, checks, rules, and effects into `mxlang-db` (or `mxdb-lang`).
- `mxlang` core must contain zero DB references.
- Add an integration test: `std + db` validates and runs a DB workflow; `std`
  alone rejects it with a clear missing-dialect error.

### Phase 6: Cleanup

- Retire compatibility aliases.
- Trim inherited docs.
- Update `mxrun` to accept an explicit dialect/extension list.
- Add extension examples: `std`, `std+db`, a custom task kind.

---

## 11. Performance and determinism guardrails

- **Resolve once, dispatch by integer.** Interned tag id to dense op id at
  module freeze. No per-step `Dict[String, ...]`.
- **Traits at registration, function pointers in the hot path.** If trait
  dispatch is costly in Mojo, adapt to function pointers.
- **No grammar-string parsing during execution.** Parse specs at dialect build
  time.
- **Keep documents immutable.** Handlers read node ids; clone only at ownership
  boundaries.
- **Small `Directive`.** Avoid the wide `Signal` with many optionals in the hot
  path.
- **Deterministic dialect composition.** Stable order, collision errors,
  versioned snapshot.
- **Persist tag names and dialect version, not numeric op ids.** Numeric ids are
  build-local.
- **Benchmark gate.** Every phase must show no meaningful regression in step
  throughput, path lookup, validation, and module load.

---

## 12. Recommended decisions

1. **Kernel knows tags, documents, tasks, handlers, not Workflow/XRules.**
2. **`mxlang.std` defines Workflow, XRules, `start/task/decision/end`, and all
   current language tags.**
3. **Extensions are explicit, compiled-in `Dialect` contributions.** No
   auto-discovery.
4. **`TagHandler`, `ExprHandler`, `DeclHandler`, `TaskKindHandler`,
   `DocumentKind`, `Extension` are the public contracts.**
5. **Handlers return `Directive`; the kernel owns frames.**
6. **`BLOCK` is the universal statement container; `IF` becomes an `IfHandler`
   returning `Run(block)`.**
7. **Workflow children are `<task name kind>`; `kind` selects a registered
   handler.**
8. **`Program` is replaced by `Module` (documents + symbols + entry + dialect).**
9. **DB is an extension that yields `<db>` effects; core has no DB tags.**
10. **Compatibility aliases keep old documents running during migration.**

---

## 13. Open decisions to settle before coding

1. **Name:** `Module` vs `Image` vs keeping `Program`. Recommendation:
   `Module`.
2. **Task syntax:** `<task name kind>` vs capitalized `<TASK>`. Recommendation:
   lowercase `task`, because it is a declaration/structural node.
3. **`BLOCK` syntax:** `<BLOCK role="then">` vs positional blocks.
   Recommendation: explicit `role`, so handlers are self-describing.
4. **Old clause tags:** keep `THEN/ELSE/BODY` as aliases, or retire them
   immediately? Recommendation: aliases first, retire after migration.
5. **`kind` required?** Recommendation: optional with default `"task"`, but
   explicit in examples and docs.
6. **Implicit fallthrough vs explicit `next`:** Recommendation: explicit `next`
   for graph workflows; declaration order only for linear workflows.
7. **XRules naming:** keep `xrules`/`xrule`, or rename to `rules`/`rule`?
   Recommendation: keep the existing names as the std dialect, model them
   generically.
8. **Tag collisions/namespacing:** flat tags + collision error + `requires`, or
   prefixed extension tags. Recommendation: flat first, revisit only if real
   collisions appear.
9. **Trait dispatch:** traits as public authoring API, function pointers
   internally. Needs a small Mojo spike to confirm.
10. **Extension packaging:** keep `std` inside `mxlang` for now, extract DB and
    domain extensions into separate repos. Recommendation: yes.
11. **`requires` syntax and version policy:** document-level dialect
    requirements. Recommendation: `requires="std/1 db/1"` checked at load.
12. **Effect typing:** generic `<db>` tree request vs typed effect fields.
    Recommendation: keep the tree request; add `EffectKindSpec` for validation,
    not for kernel logic.

---

## 14. Suggested next step

Write this document, then do a small Phase 1 spike: wrap the existing
`builtin_registry` as `Dialect.standard()` with no behavior change. That proves
the seam before touching `Program`, `Machine`, or task syntax.
