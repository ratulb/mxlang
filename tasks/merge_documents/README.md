# Merge documents

## Intent

Copy two person nodes into one merged container.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><left><person><name>Ada</name></person></left><right><person><name>Grace</name></person></right></data>
```


## Program

```xml
<workflow name='merge' version='1'><COPY from='left/person' to='merged'/><COPY from='right/person' to='merged'/><RETURN from='merged'/></workflow>
```


## Program walkthrough

1. `COPY from='left/person' to='merged'` appends Ada.
2. `COPY from='right/person' to='merged'` appends Grace.
3. `RETURN from='merged'` returns both nodes.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><person><name>Ada</name></person><person><name>Grace</name></person></result>
</expected>
```


## Key concepts

- `COPY` performs a deep clone.
- Missing target steps are created automatically.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
