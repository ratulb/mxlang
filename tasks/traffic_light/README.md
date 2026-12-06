# Traffic light graph

## Intent

Traverse a small state machine from green to red.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data/>
```


## Program

```xml
<workflow name='traffic' version='1'><start name='start'><SET path='status'><TEXT>green</TEXT></SET><next node='green'/></start><node name='green'><SET path='status'><TEXT>yellow</TEXT></SET><next node='yellow'/></node><node name='yellow'><SET path='status'><TEXT>red</TEXT></SET><next node='red'/></node><node name='red'><next node='done'/><RETURN><GET path='status'/></RETURN></node><end name='done'/></workflow>
```


## Program walkthrough

1. Named `<start>`, `<node>`, and `<end>` declarations put the workflow in graph mode.
2. `start` sets status to green and transitions to node `green`.
3. `green` sets yellow and transitions to `yellow`.
4. `yellow` sets red and transitions to `red`.
5. `red` transitions to `done` and returns `red`.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>red</result>
</expected>
```


## Key concepts

- Graph mode is inferred from named node declarations.
- `<next node='...'>` performs a graph transition.
- `RETURN` can appear inside a node.


## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
