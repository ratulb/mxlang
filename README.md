# mxlang

**The interpreter at the base of the mx stack.**

Two small pieces carry everything above them: [`mxtree`](https://github.com/ratulb/mxtree)
owns the XML, JSON and canonical-form primitives, and `mxlang` owns
interpretation. Actors, services, persistence and hosts are assembled on top of
this runtime; none of them leak back into it.

`mxlang` runs the workflow language: XML documents go in, and the only way out
is an explicit effect request that the caller resolves. No sockets, no files
unless a native asks for them, no hidden state.

> The interpreter runs your program and reports every step. It never touches
> the outside world on its own - it parks an effect and waits for you to
> resolve it.

## A program in thirty seconds

A workflow is a block of statements (or a graph of `<task>` blocks joined by
`<next to="..."/>`), and `<xrules>` are reusable functions with named
parameters and recursion (see [`docs/DESIGN.md`](docs/DESIGN.md) for the
syntax rules):

```xml
<workflow name="hello" version="1">
  <SET path="greeting"><TEXT>hello</TEXT></SET>
  <PRINT><CONCAT><GET path="greeting"/><TEXT>, </TEXT><GET path="name"/></CONCAT></PRINT>
  <RETURN><GET path="greeting"/></RETURN>
</workflow>
```

Run against `<data><name>world</name></data>` and the payload is
`hello, world`.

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

`<xrule>` declarations may appear anywhere in a unit, including inside a task
body; they are callable globally. `SEND` belongs to the actor provider, not the
kernel.

## The machine

`Machine` pins one immutable `Program` (units, symbols, entry point, frozen
op/native tables), owns a data document, and keeps a small VM state. It never
performs I/O itself.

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
in `machine.fault`; an effect is kept in `machine.pending_effect`. Read the
pending request and call `machine.resume_effect(EffectResult)` or
`machine.resume_fault(code, message)`.

Code can be swapped between generations, but only at a boundary: a new
`Program` is a new immutable generation, and a machine keeps the generation it
pinned until it finishes (the shared handle keeps old code alive). Nothing
mutates installed code mid-step - the host swaps by building a new `Program`
and starting a new machine, and restoring a snapshot against changed code
fails closed on the content hash and fingerprints.

Limits are a `MachineLimits` value given at construction:
`Machine(program, data, limits=MachineLimits(...))` with `fuel` (kernel
steps), `max_call_depth` (activation stack) and `max_output_bytes` (emitted
output). Fuel exhaustion stops the machine as `STATUS_SUSPENDED` with a
`budget` fault; `run_slice(fuel)` tops up the budget and resumes it. Depth and
output overflow fault as `depth` and `limit`.

## Effects

Effects are the only way out of the interpreter. `<INVOKE_STATIC>` parks the
machine with an `invoke` request; the caller resolves it with an
`EffectResult`:

```mojo
from mxtree import XMLform
from mxlang import (
    Machine,
    EffectResult,
    Program,
    Value,
    STATUS_EFFECT,
    STATUS_RUNNING,
    embedding_registry,
)

def main() raises:
    var sources = List[XMLform]()
    sources.append(XMLform.parse("<workflow name='e' version='1'/>"))
    var program = Program(sources^, embedding_registry())
    var machine = Machine(program^, XMLform.parse("<data/>"))
    while machine.status == STATUS_RUNNING or machine.status == STATUS_EFFECT:
        if machine.status == STATUS_EFFECT:
            var request = machine.pending_effect.value().payload
            _ = request
            # Look at request, decide what to do, then resume:
            machine.resume_effect(EffectResult.from_value(Value.from_text("done")))
        else:
            machine.run()
    print(machine.status)
```

`tools/mxrun.mojo` shows a complete in-process resolver: it dispatches the
built-in invokable table, checks capabilities, and turns native errors into
faults.

### Capabilities

Capabilities are names (`pure`, `read`, `write`, `exec`, ...). A registry
collects declared and required names and `freeze()` assigns dense bits
deterministically; policy is checked against the frozen assignment at
validation/load and at dispatch time. `INVOKE_STATIC` requires the invoked
native's declared capabilities, and `NativeCtx(root)` confines filesystem
natives to a root directory. See [`docs/CAPABILITIES.md`](docs/CAPABILITIES.md).

The built-in natives are `Xml.parse`, `Xml.serialize`, `Json.parse`,
`Json.stringify`, `Fs.read`, `Fs.write`, `Fs.exists`, `Env.get`, `Rand.int`
and `Echo`.

## Extensions

The kernel knows nothing about databases, actors or LLM providers. Those live
in `mxlang/extensions/` as independent provider tag sets - `<db>` statements,
actor `<SEND>`, LLM invoke and tool invoke - each contributing its own tags,
capability bits and fault subcodes to a `Registry`. The composition root merges
them and freezes once. Nothing is global: providers are plain values built on
demand. That is the extension mechanism proven against the kernel without
changing it.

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

Requires Mojo >= 1.3.0 and [pixi](https://pixi.sh).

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
pixi run test          # every suite + import guard
pixi run test-tasks    # the task corpus in tasks/
pixi run test-snapshot # snapshot encode/decode round-trip
pixi run bench-kernel  # step-throughput baseline
pixi run precompile    # dist/mxlang.mojoc
```

Test files are standalone `mojo run` programs with hand-written checks. New
suites must be added to `pixi.toml`; the task corpus is MANIFEST-driven
(`tasks/README.md`).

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
  xrule.mojo             XRule provider (xrule)
  xml_tags.mojo          XML view pipeline provider
  extensions/            provider tag sets outside the kernel (db, actor, llm, tool)
  natives.mojo           built-in invokables
  capability.mojo        capability names + policy
  native_ctx.mojo        NativeCtx(root) sandbox
  snapshot.mojo          durable machine snapshots
tasks/                 task corpus (MANIFEST-driven)
tests/                 test suites + import/kernel-seam guards
tools/                 mxrun, task runner, kernel benchmark
examples/              runnable workflows and demos
```

## Dependencies

`mxtree` is pinned in `pixi.toml` by git revision. It supplies `XMLform`,
`Limits`, `data_limits`, `parse_json`, and `stringify_json`. The interpreter
has no other Mojo dependency.

## License

See [LICENSE](LICENSE).
