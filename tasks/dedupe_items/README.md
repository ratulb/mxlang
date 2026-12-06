# Deduplicate items

## Intent

Keep the first occurrence of each value and drop later duplicates.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><items><item>2</item><item>3</item><item>2</item><item>5</item><item>3</item><item>7</item></items><seen/></data>
```


## Program

```xml
<workflow name='dedupe' version='1'><FOREACH var='n' path='items'><BODY><SET path='dup'><NUM>0</NUM></SET><FOREACH var='s' path='seen'><BODY><IF><EQ><GET path='s'/><GET path='n'/></EQ><THEN><SET path='dup'><NUM>1</NUM></SET><BREAK/></THEN></IF></BODY></FOREACH><IF><EQ><GET path='dup'/><NUM>0</NUM></EQ><THEN><APPEND path='seen' tag='item'><GET path='n'/></APPEND></THEN></IF></BODY></FOREACH><RETURN from='seen'/></workflow>
```


## Program walkthrough

1. `FOREACH` visits every input item.
2. For each item, `dup` starts at `0`.
3. An inner `FOREACH` over `seen` sets `dup=1` and `BREAK`s on a match.
4. If `dup` is still `0`, `APPEND` adds the item to `seen`.
5. `RETURN from='seen'` returns the deduplicated list.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><item>2</item><item>3</item><item>5</item><item>7</item></result>
</expected>
```


## Key concepts

- Nested `FOREACH` loops can implement search.
- `BREAK` leaves the innermost loop only.
- `APPEND` creates `<item>` children under `seen`.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
