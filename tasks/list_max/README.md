# List maximum

## Intent

Find the largest item value.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><items><item>4</item><item>9</item><item>2</item><item>7</item><item>5</item></items></data>
```


## Program

```xml
<workflow name='max' version='1'><SET path='max'><NUM>0</NUM></SET><FOREACH var='n' path='items'><BODY><IF><GT><GET path='n'/><GET path='max'/></GT><THEN><SET path='max'><GET path='n'/></SET></THEN></IF></BODY></FOREACH><RETURN><GET path='max'/></RETURN></workflow>
```


## Program walkthrough

1. Initialize `max` to `0`.
2. For each item, `<IF><GT>...` compares the item with the current maximum.
3. When the item is greater, `<SET path='max'>` replaces the maximum.
4. `<RETURN>` returns the final maximum.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>9</result>
</expected>
```


## Key concepts

- `GT` compares numbers.
- Conditional `SET` is the idiomatic way to update state only when a condition holds.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
