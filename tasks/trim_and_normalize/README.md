# Trim and normalize case

## Intent

Trim a string and convert it to uppercase.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><raw>  hello   world  </raw></data>
```


## Program

```xml
<workflow name='normalize' version='1'><SET path='clean'><UPPER><TRIM><GET path='raw'/></TRIM></UPPER></SET><RETURN><GET path='clean'/></RETURN></workflow>
```


## Program walkthrough

1. `<TRIM>` removes leading and trailing spaces from `raw`.
2. `<UPPER>` uppercases the trimmed text.
3. The result is stored in `clean` and returned.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>HELLO   WORLD</result>
</expected>
```


## Key concepts

- `TRIM` preserves internal whitespace.
- `UPPER` operates on decoded text.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
