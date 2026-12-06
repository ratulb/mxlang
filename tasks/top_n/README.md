# Top values above the count

## Intent

Select input values greater than the number of input values.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><items><item>8</item><item>3</item><item>10</item><item>1</item><item>7</item></items></data>
```


## Program

```xml
<workflow name='topn' version='1'><SET path='n'><COUNT path='items'/></SET><FOREACH var='v' path='items'><BODY><IF><GT><GET path='v'/><GET path='n'/></GT><THEN><APPEND path='top' tag='item'><GET path='v'/></APPEND></THEN></IF></BODY></FOREACH><RETURN from='top'/></workflow>
```


## Program walkthrough

1. `COUNT path='items'` stores the item count in `n`.
2. `FOREACH` visits each item.
3. `IF/GT` compares the item with `n`.
4. Matching values are appended to `top`.
5. `RETURN from='top'` returns the selected values.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><item>8</item><item>10</item><item>7</item></result>
</expected>
```


## Key concepts

- `COUNT` counts direct element children.
- `APPEND` can create a new output list during iteration.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
