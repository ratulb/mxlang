# List sum

## Intent

Add every `<item>` value in `items` and return the total.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><items><item>1</item><item>2</item><item>3</item><item>4</item></items></data>
```


## Program

```xml
<workflow name='sum' version='1'><SET path='total'><NUM>0</NUM></SET><FOREACH var='n' path='items'><BODY><SET path='total'><ADD><GET path='total'/><GET path='n'/></ADD></SET></BODY></FOREACH><RETURN><GET path='total'/></RETURN></workflow>
```


## Program walkthrough

1. `<SET path='total'><NUM>0</NUM></SET>` creates and initializes the accumulator.
2. `<FOREACH var='n' path='items'>` snapshots the element children of `items` and binds `n` to each child's contents.
3. `<SET path='total'><ADD>...</ADD></SET>` reads the current total and the current item, then stores their sum.
4. `<RETURN><GET path='total'/></RETURN>` copies the final total into `$out`.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>10</result>
</expected>
```


## Key concepts

- `FOREACH` snapshots children before running, so appends/removals during the loop do not change the iteration set.
- `GET path='n'` reads the bound child's direct text.
- `ADD` is integer addition when both operands are integers.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
