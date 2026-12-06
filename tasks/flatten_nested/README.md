# Flatten nested groups

## Intent

Flatten a 2x2 nested structure into one list.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><group><item>a</item><item>b</item></group><group><item>c</item><item>d</item></group></data>
```


## Program

```xml
<workflow name='flatten' version='1'><FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>2</NUM></TO><BODY><FOR var='j'><FROM><NUM>1</NUM></FROM><TO><NUM>2</NUM></TO><BODY><APPEND path='flat' tag='item'><GET path='group[i]/item[j]'/></APPEND></BODY></FOR></BODY></FOR><RETURN from='flat'/></workflow>
```


## Program walkthrough

1. Outer `FOR i = 1..2` visits each group.
2. Inner `FOR j = 1..2` visits each item in that group.
3. `APPEND path='flat' tag='item'` copies each value into `flat`.
4. `RETURN from='flat'` returns `a,b,c,d`.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><item>a</item><item>b</item><item>c</item><item>d</item></result>
</expected>
```


## Key concepts

- Nested `FOR` loops can traverse matrix-like data.
- `APPEND` builds the flattened output incrementally.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
