# Collatz length

## Intent

Count the steps needed for 27 to reach 1 under the Collatz rules.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><n>27</n></data>
```


## Program

```xml
<workflow name='collatz' version='1'><SET path='steps'><NUM>0</NUM></SET><WHILE><NE><GET path='n'/><NUM>1</NUM></NE><BODY><IF><EQ><MOD><GET path='n'/><NUM>2</NUM></MOD><NUM>0</NUM></EQ><THEN><SET path='n'><DIV><GET path='n'/><NUM>2</NUM></DIV></SET></THEN><ELSE><SET path='n'><ADD><MUL><GET path='n'/><NUM>3</NUM></MUL><NUM>1</NUM></ADD></SET></ELSE></IF><SET path='steps'><ADD><GET path='steps'/><NUM>1</NUM></ADD></SET></BODY></WHILE><RETURN><GET path='steps'/></RETURN></workflow>
```


## Program walkthrough

1. `steps` starts at `0`.
2. `WHILE n != 1` repeats until the sequence reaches 1.
3. If `n` is even, divide by 2; otherwise compute `3*n+1`.
4. Increment `steps` after each transformation.
5. `RETURN` returns the step count.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>111</result>
</expected>
```


## Key concepts

- `WHILE` re-evaluates its condition before every pass.
- `IF/ELSE` selects the parity branch.
- `DIV`, `MUL`, and `ADD` perform integer arithmetic.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
