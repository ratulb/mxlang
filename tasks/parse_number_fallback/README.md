# Parse number with fallback

## Intent

Attempt to add a non-numeric value and fall back to 0 on a type fault.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><raw>abc</raw></data>
```


## Program

```xml
<workflow name='fallback' version='1'><SET path='n'><NUM>0</NUM></SET><TRY><BODY><SET path='n'><ADD><GET path='raw'/><NUM>0</NUM></ADD></SET></BODY><CATCH code='type'><SET path='n'><NUM>0</NUM></SET></CATCH></TRY><RETURN><GET path='n'/></RETURN></workflow>
```


## Program walkthrough

1. `n` starts at `0`.
2. Inside `TRY`, `raw + 0` faults because `abc` is not a number.
3. `CATCH code='type'` sets `n` back to `0`.
4. `RETURN` returns `n`.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>0</result>
</expected>
```


## Key concepts

- `TRY/CATCH` can recover from catchable faults.
- `err/code` and `err/message` are available in the catch handler.
- Adding text to an integer raises `type`.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
