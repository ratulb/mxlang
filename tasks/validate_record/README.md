# Validate a record

## Intent

Report whether a record has a name and a positive age.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><name>Ada</name><age>-2</age></data>
```


## Program

```xml
<workflow name='validate' version='1'><SET path='report'><TEXT>valid</TEXT></SET><IF><NOT><EXISTS path='name'/></NOT><THEN><SET path='report'><TEXT>invalid:name</TEXT></SET></THEN></IF><IF><LE><GET path='age'/><NUM>0</NUM></LE><THEN><SET path='report'><CONCAT><GET path='report'/><TEXT>:age</TEXT></CONCAT></SET></THEN></IF><PRINT><GET path='report'/></PRINT><RETURN><GET path='report'/></RETURN></workflow>
```


## Program walkthrough

1. `report` starts as `valid`.
2. If `name` does not exist, append `:name`.
3. If `age <= 0`, append `:age`.
4. `PRINT` writes the report to the output buffer.
5. `RETURN` returns the report.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>valid:age</result>
</expected>
```


## Key concepts

- `EXISTS` tests for an element.
- `NOT` inverts a boolean.
- `LE` performs a numeric comparison.
- `CONCAT` appends diagnostic text.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
