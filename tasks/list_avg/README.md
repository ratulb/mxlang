# List average

## Intent

Compute the arithmetic mean of the item values.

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
<workflow name='avg' version='1'><SET path='total'><NUM>0</NUM></SET><FOREACH var='n' path='items'><BODY><SET path='total'><ADD><GET path='total'/><GET path='n'/></ADD></SET></BODY></FOREACH><SET path='n'><COUNT path='items'/></SET><SET path='avg'><QUOT><TO_FLOAT><GET path='total'/></TO_FLOAT><GET path='n'/></QUOT></SET><RETURN><GET path='avg'/></RETURN></workflow>
```


## Program walkthrough

1. Initialize `total` to `0`.
2. `FOREACH` adds each item to `total`.
3. `<SET path='n'><COUNT path='items'/></SET>` stores the item count as an integer.
4. `<TO_FLOAT>` converts the total to a float before `<QUOT>` divides by `n`.
5. `<RETURN>` returns the quotient.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>2.5</result>
</expected>
```


## Key concepts

- `COUNT` returns an integer.
- `QUOT` performs floating-point division and can produce repeating decimals.
- `TO_FLOAT` makes the division floating-point instead of integer division.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
