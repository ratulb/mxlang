# mxlang

**A workflow interpreter that can stop, be saved, and continue somewhere
else.**

`mxlang` runs programs written as XML. It does no I/O of its own: the only way
out of a running program is an explicit *effect* request, which the interpreter
parks and the caller resolves. That one rule gives you three properties:

- **Resumable.** A machine parked on an effect can be encoded to a snapshot,
  restored in another process against an equivalent program, and continued.
  Restore fails closed if the code, tag tables or fingerprints changed.
- **Replayable.** Everything the outside world contributes arrives as an
  effect result. A host that records those results can feed them back and
  get the same run again.
- **Bounded.** Fuel, call depth and output size are limits you set when you
  build the machine. Running out suspends it with a typed `budget` fault; it
  never hangs the host.

It is the interpreter at the base of a small stack.
[`mxtree`](https://github.com/ratulb/mxtree) supplies the XML, JSON and
canonical-form primitives underneath; actors, services, persistence and hosts
are assembled on top, and none of them leak back into this package. One such
host is [`mxloom`](https://github.com/ratulb/mxloom), which builds its actor
runtime for agentic workflows on `mxlang` — where a program, its data and
its messages are all the same shape, `XMLform` trees from `mxtree` — but
everything in this README is about `mxlang` itself: how to run it, write
programs for it, and embed it in a host of your own.

> The interpreter runs your program and reports every step. It never touches
> the outside world on its own — it parks an effect and waits for you to
> resolve it.

**Who this README is for.** If you just want to run a workflow, read the next
two sections and the Quick start. If you want to *write* workflows, continue
to "Writing a workflow." If you want to *embed* the interpreter or *extend*
the language, read "The machine" onward. Readers in a hurry can follow the
reading map at the end, which says what to skip.

**Who this is not for.** `mxlang` is a library for hosts that own their
effects, not a standalone service: there is no server to deploy, no database
client and no actor runtime in this package. Those are assembled by hosts on
top of it.

## The idea in one picture

A **host** (your program) builds an immutable **Program** from XML sources
and hands it, together with a data document, to a **Machine**. The machine
runs step by step. Most steps it can do alone. When a program needs something
from outside itself — a file, a database, another actor — the machine stops
and *parks*: it presents an **effect** request and waits. The host resolves
that request (or saves the parked machine and resolves it later, possibly in
another process) and hands back an effect result. The machine continues from
exactly where it stopped.

```text
  host builds ──► Program (units + frozen tables, immutable)
  host supplies data document
                        │
                        ▼
                   ┌─────────┐   needs the outside world
                   │ Machine │ ───────────────────────►  effect request
                   │  runs   │ ◄───────────────────────  host resolves it
                   └─────────┘   (or: snapshot ──► save ──► restore ──► here)
                        │
            ┌───────────┼───────────────┬────────────────┐
            ▼           ▼               ▼                ▼
          DONE     FAULTED        SUSPENDED          EFFECT
        result or  typed fault,   fuel ran out;    parked, waiting
        $out doc   uncaught       run_slice()      for the host
                                  resumes it
```

Five words carry the whole design, so here they are in plain English:

- **Effect** — a request for the outside world, parked for the host to
  resolve. The interpreter itself performs no I/O, ever.
- **Fault** — a typed failure (for example `type`, `path`, `budget`) with a
  message. Some faults can be caught by the program itself; see
  "Writing a workflow."
- **Frozen** — a tag/native table that has been sealed at build time. Tag
  numbers (op ids) and capability bits are assigned once, deterministically,
  when the registry is frozen; a running machine never sees them change.
- **Generation** — one immutable `Program` with its frozen tables. Replacing
  code means building a new generation and starting a new machine on it;
  there is no editing a machine mid-step.
- **Unit** — one prepared XML source document (a workflow, a rules file, …)
  that has been parsed, bound to the frozen tables, and validated.

## A program in thirty seconds

A workflow is a block of statements (or a graph of `<task>` blocks joined by
`<next to="..."/>`). Reusable functions are `<xrule>`s with named parameters,
recursion included.

```xml
<workflow name="hello" version="1">
  <SET path="greeting"><TEXT>hello</TEXT></SET>
  <PRINT><CONCAT><GET path="greeting"/><TEXT>, </TEXT><GET path="name"/></CONCAT></PRINT>
  <RETURN><GET path="greeting"/></RETURN>
</workflow>
```

Run against `<data><name>world</name></data>`, the output is `hello, world`.

```xml
<xrules>
  <xrule name="gcd" params="a b">
    <IF>
      <EQ><GET path="b"/><NUM>0</NUM></EQ>
      <THEN><RETURN><GET path="a"/></RETURN></THEN>
      <ELSE>
        <CALL rule="gcd" into="r">
          <ARG name="a"><GET path="b"/></ARG>
          <ARG name="b"><MOD><GET path="a"/><GET path="b"/></MOD></ARG>
        </CALL>
        <RETURN><GET path="r"/></RETURN>
      </ELSE>
    </IF>
  </xrule>
</xrules>
```

`<xrules>` is an optional container — typically the root of a standalone
rules unit — and `<xrule>` declarations may appear anywhere in a unit,
including inside a task body; they are callable globally. The full syntax
rules are in [`docs/DESIGN.md`](docs/DESIGN.md#13-workflow-and-xrule-syntax).

**If you only want to run workflows**, you have everything you need to start:
make it bigger with the next sections when you are ready.

## Quick start

Requires Mojo >= 1.3.0 and [pixi](https://pixi.sh) (tested with pixi 0.87.0).

```bash
git clone https://github.com/ratulb/mxlang
cd mxlang
pixi install
pixi run test
```

Run a workflow:

```bash
pixi run mxrun examples/hello.xml --data examples/hello_data.xml
pixi run mxrun examples/gcd.xml --data examples/gcd_data.xml --rules examples/gcd_rules.xml
```

The runner prints one `<RESPONSE>` envelope on stdout:

```xml
<RESPONSE status="SUCCESS" corr="">
  <meta steps="4"/>
  <payload>
    <result>hello</result>
    <output>hello, world</output>
  </payload>
</RESPONSE>
```

`mxrun` is a complete in-process host: it resolves effects through its
built-in native table, so simple workflows run end to end with no other
code. (`steps="4"` is the machine's step count for hello; gcd reports its
own.) From here on, this README explains what you just ran — first the
language, then the machine underneath it.

## Writing a workflow

If the thirty-second tour whetted your appetite, this section is the
five-minute version of the language. [`tasks/README.md`](tasks/README.md) is
the fuller primer, and `DESIGN.md §13` is normative where they differ.

### Reading the hello program, tag by tag

Uppercase tags are code. Lowercase tags (`workflow`, `task`, `xrule`) are
declarations. Anything else is data. In hello:

- `<SET path="greeting">…</SET>` evaluates its child expression and writes
  the result into the working document at path `greeting`.
- `<GET path="name"/>` reads the text at a path. `<TEXT>` and `<NUM>` are
  literal values. `<CONCAT>` joins its children into one text value.
- `<PRINT>…</PRINT>` appends its value to the machine's output text.
- `<RETURN>…</RETURN>` ends the current unit and delivers its value as the
  result (written into the `$out` document — see below). Inside a `<CALL>`,
  the returned value goes to the caller's `into` path instead.

Statements such as `SET`, `IF` and `WHILE` do things; expressions such as
`GET`, `ADD` and `CONCAT` compute values. Keeping the two apart is most of
the language.

### Documents and paths: where values live

Each running unit works over four documents. Paths name a place in one of
them:

| Root | Who writes it | What it is |
|---|---|---|
| *no root* (bare name) | the program | the scratch / working document — starts as your data document |
| `$out` | the program | the result document; `RETURN` delivers here |
| `$in` | the host only | read-only input for this delivery |
| `$msg` | the host only | read-only message headers for this delivery |

A bare path such as `greeting` or `items/total` addresses the scratch
document. `$in`, `$msg` and `$out` are written with the root, as in
`$out/result`. Writing to `$in` or `$msg` is a `static` fault — they are
read-only by construction. (Hosts supply `$in`/`$msg` per delivery with
`Machine.set_scope`; plain `mxrun` runs start with an empty input.) Path
steps are separated by `/`; `items[2]` selects the second same-named child,
`items[i]` selects by the runtime value of `i`, and a final `@name` step
reads an attribute.

### The standard tag set at a glance

The standard language (`embedding_registry()`) has three families:

- **Expressions** (compute a scalar): literals `NUM`, `TEXT`, `CHAR`;
  reads `GET`, `EXISTS`, `COUNT`; arithmetic `ADD`, `SUB`, `MUL`, `DIV`,
  `MOD`, `QUOT`; comparisons `EQ`, `NE`, `GT`, `LT`, `GE`, `LE`; logic
  `AND`, `OR`, `NOT`; text `CONCAT`, `LEN`, `SUBSTR`, `CONTAINS`,
  `STARTS_WITH`, `ENDS_WITH`, `UPPER`, `LOWER`, `TRIM`, `REPLACE`,
  `INDEX_OF`, `JOIN`; conversions `TO_FLOAT`, `FLOOR`, `CEIL`, `ROUND`,
  `TRUNC`.
- **Statements** (do something): `SET`, `PRINT`, `COPY`, `APPEND`, `REMOVE`,
  `SPLIT`, `IF`, `WHILE`, `FOR`, `FOREACH`, `BREAK`, `CONTINUE`, `TRY`,
  `RETURN`, `HALT`, `FAIL`, `CALL`, and the sequence container `SEQ`.
- **Declarations** (structure, not execution): `workflow`/`task`/`next`
  for task graphs, `xrule` for named, reusable, recursive functions, and
  `XML` for view pipelines (below).

Workflows come in two shapes, decided by whether any `<task>` exists: a
plain **block** of statements, or a **task graph** where `<next to="…"/>`
jumps between tasks and `CALL` is the only way back. A task with no `next`
ends the workflow. Cycles are allowed and bounded by fuel.

### Handling failure: TRY, CATCH, FINALLY

Failures are typed **faults**. Five base codes are catchable — `type`,
`arith`, `path`, `native`, `user` — and a `CATCH` naming any other code is
rejected at load time. `FINALLY` always runs, even when the body returns or
faults:

```xml
<workflow name="trydemo" version="1">
  <TRY>
    <BODY><FAIL><TEXT>user</TEXT><TEXT>something went wrong</TEXT></FAIL></BODY>
    <CATCH code="user"><SET path="error"><TEXT>handled</TEXT></SET></CATCH>
    <FINALLY><SET path="done"><TEXT>always</TEXT></SET></FINALLY>
  </TRY>
  <RETURN><GET path="error"/></RETURN>
</workflow>
```

`<FAIL>` raises a fault with the given code and message; here `CATCH
code="user"` handles it, `FINALLY` still stamps the scratch document, and
the workflow returns `handled`. An uncaught fault ends the run as
`STATUS_FAULTED` with the fault kept in `machine.fault`.

### Asking questions of XML: view pipelines

`<XML from="root" into="result">` runs a pipeline of `mxtree.XML` view
operations over an element: `CHILDREN`, `DESCENDANTS`, `PARENTS`, `SELECT`,
`WHERE_TAG`, `WHERE_ATTR`, `WITHOUT_ATTR`, `WHERE_TEXT`, `REV`, `DISTINCT`,
`TAKE`, `SKIP`, `SORT_BY_ATTR`, and the terminals `TEXTS`, `ATTRS`, `TAGS`.

```xml
<XML from="root" into="ids">
  <DESCENDANTS/>
  <WHERE_TAG tag="item"/>
  <SORT_BY_ATTR name="id"/>
  <ATTRS name="id" sep=","/>
</XML>
```

The final view is written as a carrier element under `into`; a terminal
writes joined text instead. This is the tool to reach for when a data
document is richer than simple paths — sorting, filtering and flattening
without loops.

**Workflow authors can stop here** and write programs. Everything below is
for hosts embedding the interpreter, readers who want the machinery, and
authors extending the language with their own tags.

## The machine

`Machine` pins one immutable `Program` (units, symbols, entry point, frozen
op/native tables), owns a data document, and keeps a small VM state.

```mojo
from mxtree import XMLform
from mxlang import Machine, Program, embedding_registry

def main() raises:
    var sources = List[XMLform]()
    sources.append(
        XMLform.parse(
            "<workflow name='demo' version='1'>"
            "<SET path='x'><NUM>1</NUM></SET>"
            "<WHILE><LT><GET path='x'/><NUM>5</NUM></LT><BODY>"
            "<SET path='x'><ADD><GET path='x'/><NUM>1</NUM></ADD></SET>"
            "</BODY></WHILE>"
            "<RETURN><GET path='x'/></RETURN>"
            "</workflow>"
        )
    )
    var program = Program(sources^, embedding_registry())
    var machine = Machine(program^, XMLform.parse("<data/>"))
    machine.run()
    print(machine.result().canonical())   # 5
    print(machine.data().toString())      # <data><x>5</x></data>
    print(machine.steps)
```

`Machine.run()` steps until completion, a fault, or an effect. A fault is
kept in `machine.fault`; an effect in `machine.pending_effect`.

Code is replaced only at a boundary. A new `Program` is a new immutable
generation; a running machine keeps the one it pinned (the shared handle
keeps old code alive until its last user releases it). There is no edit
mid-step — a host that wants new code builds a new `Program` and a new
`Machine`, and swaps them in at an idle boundary of its own choosing.

### Limits

`Machine(program, data, limits=MachineLimits(...))` takes `fuel` (kernel
steps), `max_call_depth` and `max_output_bytes`. Fuel exhaustion stops the
machine as `STATUS_SUSPENDED` with a `budget` fault; `run_slice(fuel)` tops
the budget up and resumes it. Depth and output overflow fault as `depth`
and `limit`. Suspend-and-resume with `run_slice` is equivalent to one
uninterrupted run; exact step counts are observable but not contractual.

## Stop, save, continue

`<INVOKE_STATIC>` is how a program asks for something outside itself. The
machine parks with a pending request; you decide what happens next. Because
nothing else is in flight — no half-finished I/O, no threads inside the
machine — the parked state can be written out as data and restored
elsewhere:

```mojo
from mxtree import XMLform
from mxlang import (
    STATUS_DONE, STATUS_EFFECT, Echo, EffectResult, Machine, Program, Value,
    embedding_authoring_registry,
)
from mxlang.snapshot import decode_machine_snapshot, encode_machine_snapshot

def build() raises -> Program:
    var sources = List[XMLform]()
    sources.append(XMLform.parse(
        "<workflow name='order' version='1'>"
        "<SET path='x'><NUM>10</NUM></SET>"
        "<INVOKE_STATIC name='Echo' into='r'><TEXT>&lt;p&gt;hi&lt;/p&gt;</TEXT></INVOKE_STATIC>"
        "<SET path='y'><GET path='r'/></SET>"
        "</workflow>"
    ))
    var registry = embedding_authoring_registry()
    registry.register_native[Echo]()
    return Program(sources^, registry.freeze())

def main() raises:
    # Process one: run until the program needs the outside world.
    var program = build()
    var machine = Machine(program^, XMLform.parse("<data/>"))
    machine.run()
    print(machine.status == STATUS_EFFECT)            # True: parked
    var saved = encode_machine_snapshot(machine).toString()

    # Process two, later: rebuild the same program, restore, resolve, finish.
    var restored = decode_machine_snapshot(build(), XMLform.parse(saved))
    restored.resume_effect(EffectResult.from_value(Value.from_text("done")))
    print(restored.status == STATUS_DONE)             # True
    print(restored.data().toString())
```

Change the program between the two steps and `decode_machine_snapshot`
raises instead of resuming: snapshots identify the program by content
hashes and node ids, restore rebinds the code from a freshly built
`Program` (any stored op ids are rechecked against the binding, never
trusted), and fails closed on any mismatch.

A snapshot is one way to make a parked machine durable. A host with its own
journal may instead record each effect and its result as the run proceeds,
then rebuild the machine at a boundary and replay the recorded results —
the same resumability, with the storage format owned by the host. Either
way, the rule that makes both possible is mxlang's: the outside world only
ever enters as effect results.

## Effects and natives

Effects are resolved by the host, in one of two ways. `tools/mxrun.mojo` is
a complete in-process resolver: it dispatches the built-in invokable table,
checks capabilities, and turns native errors into faults. Embedders instead
supply their own `EffectHandler` (see `mxlang/runner.mojo`): the handler
inspects `machine.pending_effect`, does the real work, and calls
`machine.resume_effect(...)` or `machine.resume_fault(...)`. `run_case`
drives a whole run through a handler and formats the result envelope —
that is exactly what `mxrun` does.

Pure natives — `Xml.parse`, `Xml.serialize`, `Json.parse`,
`Json.stringify` — run inline. Natives that reach the host — `Fs.read`,
`Fs.write`, `Fs.exists`, `Env.get`, `Rand.int`, `Echo` — park the machine
as effects, which the host resolves through its invokable table. One caveat
when experimenting with `mxrun`: its baseline table registers eight
natives (`Xml.*`, `Json.*`, `Fs.*`, `Echo`); `Env.get` and `Rand.int` are
defined and available to embedders, but are not in that baseline table.

### Capabilities

Capabilities are names (`pure`, `read`, `write`, `exec`, ...). A registry
collects declared and required names and `freeze()` assigns dense bits
deterministically; policy is checked against the frozen assignment at load
and at dispatch. `INVOKE_STATIC` requires the invoked native's declared
capabilities, and `NativeCtx(root)` confines filesystem natives to a root
directory (an absolute path is accepted only if it resolves inside the
root). See [`docs/CAPABILITIES.md`](docs/CAPABILITIES.md).

## Extensions

The kernel knows nothing about databases, actors or LLM providers. Those
live in `mxlang/extensions/` as independent provider tag sets — flat DB
statements such as `GET_DOCUMENT`, `PUT_DOCUMENT` and `TXN`, actor `SEND`
and `ASK`, the `<llm>` invoke, and `INVOKE_TOOL` — each contributing its
own tags, capability names and fault subcodes to a `Registry`. The
composition root merges them and freezes once:

```mojo
from mxlang import Program, embedding_authoring_registry
from mxlang.extensions import DbTags

var registry = embedding_authoring_registry()
DbTags.register(registry)
var program = Program(sources^, registry.freeze())
```

Nothing is global, and extending the language never touches the kernel: a
provider is a plain value you build, register, and freeze. Duplicate tags
or native names fail closed at freeze; extension subcodes never invent new
base fault codes. `tools/check_kernel_seam.py` guards the boundary
mechanically — see the Tests section below.

## Tests

```bash
pixi run test          # every suite + import/kernel-seam guards
pixi run test-tasks    # the task corpus in tasks/
pixi run test-snapshot # snapshot encode/decode round-trip
pixi run bench-kernel  # step-throughput baseline
pixi run precompile    # dist/mxlang.mojoc
```

Test files are standalone `mojo run` programs with hand-written checks. New
suites must be added to `pixi.toml`; the task corpus is MANIFEST-driven
(`tasks/README.md`). The suites group by concern:

| Concern | Suites |
|---|---|
| Kernel & loading | activation loop, program, bind/link, scope, tag context, op-spec registry, callable, generation |
| Language & workflow | conformance, language, workflow, xrule, target invoke, XML tags |
| Effects, natives & snapshots | capability, native table/context, snapshot |
| Extensions | extension registry, DB, actor, LLM, faults/capabilities, external provider |

… plus two Python guards run by `pixi run test`: `check_imports.py`
(no forbidden sibling dependencies) and `check_kernel_seam.py`
(extensions stay outside the kernel).

## Status

Pre-1.0. The interpreter is exercised by the suites above and by the
runtime built on it, but the API and the exact tag spellings may still
change, and there are no releases yet. It is a library for hosts that own
their effects, not a standalone service.

## Reading map and glossary

- [`docs/DESIGN.md`](docs/DESIGN.md) — how the interpreter is put together
  and the contracts it honors. Start here to go deeper; §13 is the
  normative workflow/xrule syntax.
- [`docs/CAPABILITIES.md`](docs/CAPABILITIES.md) — the capability model.
- [`tasks/README.md`](tasks/README.md) — the language primer and the
  27-case task corpus format.

Glossary: **unit** (one prepared XML source), **program** (all units linked
with symbols, entry and frozen tables), **generation** (one immutable
program), **op** (one tag's frozen table entry), **effect** (a parked
request for the outside world), **fault** (a typed failure), **parked** (a
machine stopped at an effect boundary, ready to save or resume).

## Layout

```text
mxlang/                  the interpreter package
  __init__.mojo          public surface (flat re-exports)
  -- kernel core --
  activation_loop.mojo   Machine kernel loop
  activation.mojo        Activation record (fixed-size VM frame)
  directive.mojo         tag -> kernel step results
  unwind.mojo            RETURN/BREAK/CONTINUE/FAULT unwind stack
  tag_ctx.mojo           TagCtx: scope, paths, blobs, effect plumbing
  scope.mojo             lexical scope/value table
  limits.mojo            MachineLimits (fuel, depth, output)
  fault.mojo             Fault + base codes, catchability
  effect.mojo            Effect request record
  effect_result.mojo     EffectResult / EffectPart back to the machine
  code_view.mojo         CodeHandle/CodeView pinning a Program
  -- loading & registries --
  program.mojo           Program: units, symbols, entry, frozen tables
  unit.mojo              Unit + Symbol records
  callable.mojo          global callable identity
  bind.mojo              node -> op binding lookup
  link_unit.mojo         per-unit linking
  link_check.mojo        duplicate-symbol check
  validate_unit.mojo     load-time validation pipeline
  registry.mojo          Registry + FrozenRegistry (freeze, fingerprints)
  op_spec.mojo           OpSpec contract (the six tag operations)
  composition.mojo       merge_registries (composition root)
  -- values, paths, capabilities, natives --
  numbers.mojo           Value/Number, checked arithmetic
  paths.mojo             path parsing and document addressing
  common.mojo            shared constants and helpers
  capability.mojo        capability names + policy, frozen bits
  invokables.mojo        InvokableTable, NativeSpec
  native.mojo            Native marker
  native_ctx.mojo        NativeCtx(root) sandbox
  natives.mojo           built-in invokables
  -- standard tags --
  standard.mojo          embedding_registry() composition
  std_statements.mojo    standard statement tags
  target_exprs.mojo      standard expression tags
  target_invoke.mojo     INVOKE_STATIC
  workflow.mojo          Workflow provider (workflow/task/next)
  xrule.mojo             XRule provider (xrules/xrule)
  xml_tags.mojo          XML view pipeline provider
  seq.mojo               plain sequence blocks
  -- host glue & snapshots --
  runner.mojo            run_case, envelopes, InvokeHandler
  effect_sink.mojo       host-side effect sink trait
  snapshot.mojo          durable machine snapshots
  extensions/            provider tag sets outside the kernel
    db_tags.mojo           GET_DOCUMENT, PUT_DOCUMENT, TXN, ...
    actor_tags.mojo        SEND, ASK
    llm_tags.mojo          <llm> invoke
    tool_invoke_tags.mojo  INVOKE_TOOL
tasks/                   task corpus (MANIFEST-driven)
tests/                   test suites
tools/                   mxrun, task runner, kernel benchmark, import/kernel-seam guards
examples/                runnable workflows and demos
```

## Dependencies

`mxtree` is pinned in `pixi.toml` by git revision. It supplies `XMLform`,
`Limits`, `data_limits`, `parse_json`, and `stringify_json`. The interpreter
has no other Mojo dependency.

## License

MIT — see [LICENSE](LICENSE).
