# Filter orders

## Intent

Emit the ids of orders whose total is greater than 100.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><orders><order><id>a</id><total>80</total></order><order><id>b</id><total>120</total></order><order><id>c</id><total>50</total></order><order><id>d</id><total>300</total></order></orders></data>
```


## Program

```xml
<workflow name='filter' version='1'><FOREACH var='o' path='orders'><BODY><IF><GT><GET path='o/total'/><NUM>100</NUM></GT><THEN><APPEND path='large' tag='order'><GET path='o/id'/></APPEND></THEN></IF></BODY></FOREACH><RETURN from='large'/></workflow>
```


## Program walkthrough

1. `FOREACH` visits each order.
2. `IF/GT` compares `o/total` with `100`.
3. Matching ids are appended to `large` as `<order>` elements.
4. `RETURN from='large'` returns the filtered list.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><order>b</order><order>d</order></result>
</expected>
```


## Key concepts

- `GT` is a numeric comparison.
- `APPEND` can build an output list during iteration.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
