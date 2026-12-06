# mxlang

**A pure, standalone Mojo interpreter for `Workflow` + `XRules` + `Effect`.**

`mxlang` executes the workflow language and nothing else: no actors, no
services, no scheduler, no persistence, no database statements, and no hidden
I/O. A document goes in, a machine steps it, and effects are explicit requests
that the caller resolves. The tree/XML/JSON primitives come from
[`mxtree`](https://github.com/ratulb/mxtree); this repo owns only interpretation.

## Status

The target kernel has cut over. `Program` (units, symbols, entry, frozen op/
native tables) and `Machine` (Activations, directives, scopes, effect parking,
fuel, faults) are the engine; `Effect{kind,payload,seq}` is slim. `Workflow`
and `XRule` are provider tag sets composed by `embedding_registry()`. The
legacy `Frame`/`Control` engine, graph mode, the rules document, and `SEND`
(owned by `mxactors`) are removed.

`pixi run test` runs 14 test suites plus the import guard (508 passed, 0 failed
at the latest slice). This repo is not cross-verified against `mxcore`;
`mxcore/docs/VISION.md` is the normative target.

## Quick start

Requires Mojo ≥ 1.2.0 and [pixi](https://pixi.sh).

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
  <meta steps="13" expr="31"/>
  <payload>
    <result>6</result>
  </payload>
</RESPONSE>
```

## What is in scope

| In scope | Out of scope |
|---|---|
| Parse and validate `<workflow>` / `<xrules>` | Actors, mailboxes, scheduling |
| Execute statements, expressions, rules, graph nodes | Services and manifests |
| Faults, `TRY`/`CATCH`/`FINALLY`, fuel, limits | Persistence and stores |
| Explicit `<invoke>` effects and `EffectResult` | DB statements (`GET_DOCUMENT`, `PUT_DOCUMENT`, `SCAN`, `REFERRERS`, `TXN`) |
| In-process native invokables (`Xml.*`, `Json.*`, `Fs.*`, `Env.Get`, `Rand.Int`, `Echo`) | Networking and hosts |

## The machine

`Machine` owns a program, a data document, an optional rules document, and a
small VM state. It never performs I/O itself.

```mojo
from mxtree import XMLform
from mxlang import Machine

def main() raises:
    var program = XMLform.parse(
        "<workflow name='demo' version='1'>"
        "<SET path='x'><NUM>1</NUM></SET>"
        "<WHILE><LT><GET path='x'/><NUM>5</NUM></LT><BODY>"
        "<SET path='x'><ADD><GET path='x'/><NUM>1</NUM></ADD></SET>"
        "</BODY></WHILE>"
        "<RETURN><GET path='x'/></RETURN>"
        "</workflow>"
    )
    var data = XMLform.parse("<data/>")
    var machine = Machine(program, data)
    machine.run()
    print(machine.result.toString())   # <out>5</out>
    print(data.toString())             # <data><x>5</x></data>
    print(machine.steps)
```

Run it:

```bash
pixi run mojo run -I . snippet.mojo
```

`Machine.run()` steps until completion, a fault, or an effect. A fault is kept
in `machine.fault`; an effect is kept in `machine.pending_effect`. Read the
pending request and call `machine.resume(...)` / `machine.resume_fault(...)`.
After an effect is pending, `step()` raises `state` until it is resumed.

### Fuel and limits

```mojo
from mxlang import MachineLimits

def main():
    var limits = MachineLimits(fuel=10_000, max_call_depth=32, max_output_bytes=4096)
    print(limits.fuel, limits.max_call_depth, limits.max_output_bytes)
```

Fuel exhaustion stops the machine as `STATUS_SUSPENDED` with a `budget` fault.
`max_output_bytes` bounds accumulated output; `max_call_depth` bounds rule/`CALL`
nesting.

## Effects

Effects are the only way out of the interpreter. `<INVOKE_STATIC>` parks the
machine with an `invoke` request; the caller resolves it with an `EffectResult`:

```mojo
from mxtree import XMLform
from mxlang import (
    Machine,
    EffectResult,
    Value,
    STATUS_RUNNING,
    STATUS_EFFECT,
)

def main() raises:
    var machine = Machine(
        XMLform.parse("<workflow name='e' version='1'/>"),
        XMLform.parse("<data/>"),
    )
    while machine.status == STATUS_RUNNING or machine.status == STATUS_EFFECT:
        if machine.status == STATUS_EFFECT:
            var request = machine.pending_effect.value().request
            _ = request
            # Look at request, decide what to do, then resume:
            machine.resume(EffectResult.from_value(Value.from_text("done")))
        else:
            _ = machine.step()
    print(machine.status)
```

`tools/mxrun.mojo` shows a complete in-process resolver: it dispatches the
built-in invokable table, checks capabilities, and turns native errors into
faults. There is no `<db>` request and no store in this repo.

### Capabilities

`CAP_PURE`, `CAP_READ`, `CAP_WRITE`, `CAP_EXEC`, `CAP_NET`, `CAP_IPC`, and
`CAP_ALL` gate `INVOKE_STATIC` at validation time. `NativeCtx(root)` confines
filesystem natives to a root directory. See
[`docs/CAPABILITIES.md`](docs/CAPABILITIES.md) for how the flags work, where
checks run, and how to extend the vocabulary.

## Rules and workflows

`XRules` are reusable functions with named parameters and recursion:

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
body; they are callable globally. A workflow is either a block of statements or
a graph of named `<task>` blocks joined by `<next to="..."/>` (see
[`docs/DESIGN.md`](docs/DESIGN.md) §23). `SEND` belongs to the actor provider,
not `mxlang`.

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

## Layout

```
mxlang/            the interpreter package
  activation_loop.mojo  Machine kernel loop
  program.mojo      Program: units, symbols, entry, frozen tables
  std_statements.mojo  standard statement tag set
  target_exprs.mojo    standard expression tag set
  workflow.mojo     Workflow provider (workflow/task/next)
  xrule.mojo        XRule provider (xrule)
  xml_tags.mojo     XML view pipeline provider
  seq.mojo          shared sequence handlers
  scope.mojo        scope table
  op_spec.mojo      OpSpec contract
  registry.mojo     Registry + FrozenRegistry
  tag_ctx.mojo      TagCtx
  unit.mojo         Unit, Symbol
  activation.mojo   Activation
  directive.mojo    Directive
  unwind.mojo       UnwindStack
  effect.mojo       Effect
  natives.mojo      built-in invokables
tasks/             27-case task corpus
tests/             14 test suites + import guard
tools/             mxrun + task runner
examples/          runnable workflows and demos
```

## Tests

```bash
pixi run test          # core + graph
pixi run test-core
pixi run test-graph
pixi run precompile    # dist/mxlang.mojoc
```

The suite covers values and arithmetic, paths, control flow, rules, validation,
faults, graph traversal, frames, effects, native sandboxing, and JSON natives.

## Dependencies

`mxtree` is pinned in `pixi.toml` by git revision. It supplies `XMLform`,
`Limits`, `data_limits`, `parse_json`, and `stringify_json`. The interpreter has
no other Mojo dependency.

## License

See [LICENSE](LICENSE).
