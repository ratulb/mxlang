# Bubble sort

## Intent

Sort five values in ascending order using nested loops and swaps.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><item>5</item><item>1</item><item>4</item><item>2</item><item>3</item></data>
```


## Program

```xml
<workflow name='sort' version='1'><FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>5</NUM></TO><BODY><FOR var='j'><FROM><NUM>1</NUM></FROM><TO><NUM>5</NUM></TO><BODY><IF><LT><GET path='item[i]'/><GET path='item[j]'/></LT><THEN><SET path='tmp'><GET path='item[i]'/></SET><SET path='item[i]'><GET path='item[j]'/></SET><SET path='item[j]'><GET path='tmp'/></SET></THEN></IF></BODY></FOR></BODY></FOR><COPY from='item[1]' to='sorted' as='item'/><COPY from='item[2]' to='sorted' as='item'/><COPY from='item[3]' to='sorted' as='item'/><COPY from='item[4]' to='sorted' as='item'/><COPY from='item[5]' to='sorted' as='item'/><RETURN from='sorted'/></workflow>
```


## Program walkthrough

1. Two nested `FOR` loops compare `item[i]` and `item[j]`.
2. When `item[i] < item[j]`, three `SET` statements swap the values using `tmp`.
3. After sorting, five `COPY ... as='item'` statements copy the sorted values into `sorted`.
4. `RETURN from='sorted'` returns the sorted list.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><item>1</item><item>2</item><item>3</item><item>4</item><item>5</item></result>
</expected>
```


## Key concepts

- `LT` is a numeric comparison.
- `SET` can swap values when a temporary path is used.
- Indexed `FOR` variables can address siblings such as `item[i]`.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
