# mxlang

**A workflow interpreter that can stop, be saved, and continue somewhere
else.**

`mxlang` runs programs written as XML. It does no I/O of its own: the only way
out of a running program is an explicit *effect* request, which the interpreter
parks and the caller resolves. That one rule gives you three properties:

- **Resumable.** A machine parked on an effect can be encoded to a snapshot,
  restored in another process against an equivalent program, and continued.
  Restore fails closed if the code, tag tables or fingerprints changed.
- **Replayable.** Everything the outside world contributes arrives as an effect
  result, so a host that records those results is designed to be able to feed
  them back and get the same run again.
- **Bounded.** Fuel, call depth and output size are limits you set when you
  build the machine. Running out suspends it with a typed `budget` fault; it
  never hangs the host.

It is the interpreter at the base of a small stack.
[`mxtree`](https://github.com/ratulb/mxtree) supplies the XML, JSON and
canonical-form primitives underneath; actors, services, persistence and hosts
are assembled on top, and none of them leak back into this package.

> The interpreter runs your program and reports every step. It never touches
> the outside world on its own - it parks an effect and waits for you to
> resolve it.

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

`<xrules>` is an optional container - typically the root of a standalone rules
unit - and `<xrule>` declarations may appear anywhere in a unit, including
inside a task body; they are callable globally. The full syntax rules are in
[`docs/DESIGN.md`](docs/DESIGN.md#13-workflow-and-xrule-syntax).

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

`Machine.run()` steps until completion, a fault, or an effect. A fault is kept
in `machine.fault`; an effect in `machine.pending_effect`.

Code is replaced only at a boundary. A new `Program` is a new immutable
generation; a running machine keeps the one it pinned (the shared handle keeps
old code alive until its last user releases it). There is no edit mid-step.

### Limits

`Machine(program, data, limits=MachineLimits(...))` takes `fuel` (kernel
steps), `max_call_depth` and `max_output_bytes`. Fuel exhaustion stops the
machine as `STATUS_SUSPENDED` with a `budget` fault; `run_slice(fuel)` tops the
budget up and resumes it. Depth and output overflow fault as `depth` and
`limit`.

## Stop, save, continue

`<INVOKE_STATIC>` is how a program asks for something outside itself. The
machine parks with a pending request; you decide what happens next. Because
nothing else is in flight, the parked state can be written out and restored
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

Change the program between the two steps and `decode_machine_snapshot` raises
instead of resuming: snapshots record content hashes and node ids, never op
ids, so restore rebinds the code and fails closed on any mismatch.

## Effects and natives

`tools/mxrun.mojo` is a complete in-process resolver: it dispatches the
built-in invokable table, checks capabilities, and turns native errors into
faults.

Pure natives - `Xml.parse`, `Xml.serialize`, `Json.parse`, `Json.stringify` -
run inline. Natives that reach the host - `Fs.read`, `Fs.write`, `Fs.exists`,
`Env.get`, `Rand.int`, `Echo` - park the machine as effects, which the host
resolves through its invokable table.

### Capabilities

Capabilities are names (`pure`, `read`, `write`, `exec`, ...). A registry
collects declared and required names and `freeze()` assigns dense bits
deterministically; policy is checked against the frozen assignment at load and
at dispatch. `INVOKE_STATIC` requires the invoked native's declared
capabilities, and `NativeCtx(root)` confines filesystem natives to a root
directory (an absolute path is accepted only if it resolves inside the root).
See [`docs/CAPABILITIES.md`](docs/CAPABILITIES.md).

## Extensions

The kernel knows nothing about databases, actors or LLM providers. Those live
in `mxlang/extensions/` as independent provider tag sets - `<db>` statements,
actor `<SEND>`, LLM invoke and tool invoke - each contributing its own tags,
capability bits and fault subcodes to a `Registry`. The composition root merges
them and freezes once. Nothing is global.

## XML views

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

The final view is written as a carrier element under `into`; a terminal writes
joined text instead.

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
(`tasks/README.md`).

## Status

Pre-1.0. The interpreter is exercised by the suites above and by the runtime
built on it, but the API and the exact tag spellings may still change, and
there are no releases yet. It is a library for hosts that own their effects,
not a standalone service.

## Docs

- [`docs/DESIGN.md`](docs/DESIGN.md) - how the interpreter is put together and
  the contracts it honors.
- [`docs/CAPABILITIES.md`](docs/CAPABILITIES.md) - the capability model.

## Layout

```
mxlang/                the interpreter package
  activation_loop.mojo   Machine kernel loop
  program.mojo           Program: units, symbols, entry, frozen tables
  registry.mojo          Registry + FrozenRegistry
  op_spec.mojo           OpSpec contract
  standard.mojo          standard tag set + embedding_registry()
  std_statements.mojo    standard statement tags
  target_exprs.mojo      standard expression tags
  workflow.mojo          Workflow provider (workflow/task/next)
  xrule.mojo             XRule provider (xrules/xrule)
  xml_tags.mojo          XML view pipeline provider
  extensions/            provider tag sets outside the kernel (db, actor, llm, tool)
  natives.mojo           built-in invokables
  capability.mojo        capability names + policy
  native_ctx.mojo        NativeCtx(root) sandbox
  snapshot.mojo          durable machine snapshots
tasks/                 task corpus (MANIFEST-driven)
tests/                 test suites
tools/                 mxrun, task runner, kernel benchmark, import/kernel-seam guards
examples/              runnable workflows and demos
```

## Dependencies

`mxtree` is pinned in `pixi.toml` by git revision. It supplies `XMLform`,
`Limits`, `data_limits`, `parse_json`, and `stringify_json`. The interpreter
has no other Mojo dependency.

## License

MIT - see [LICENSE](LICENSE).
