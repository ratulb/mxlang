# Word count

## Intent

Count space-separated words in a literal sentence.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data/>
```


## Program

```xml
<workflow name='words' version='1'><SPLIT sep=' ' into='word'><TEXT>one two three four five</TEXT></SPLIT><SET path='count'><COUNT path='word'/></SET><RETURN><GET path='count'/></RETURN></workflow>
```


## Program walkthrough

1. `<SPLIT sep=' ' into='word'>` splits the literal text into `word/item` children.
2. `<COUNT path='word'>` counts those children.
3. `<RETURN>` returns the count.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>5</result>
</expected>
```


## Key concepts

- A literal `<TEXT>` can be the expression child of `SPLIT`.
- `COUNT` operates on the resulting container.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
