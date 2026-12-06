# Rename a field

## Intent

Rename `name` to `full_name` while preserving age.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><records><record><name>Ada</name><age>36</age></record><record><name>Grace</name><age>45</age></record><record><name>Linus</name><age>55</age></record></records></data>
```


## Program

```xml
<workflow name='rename' version='1'><FOREACH var='rec' path='records'><BODY><SET path='rec/full_name'><GET path='rec/name'/></SET><REMOVE path='rec/name'/></BODY></FOREACH><FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>3</NUM></TO><BODY><SET path='renamed/record[i]/full_name'><GET path='records/record[i]/name'/></SET><SET path='renamed/record[i]/age'><GET path='records/record[i]/age'/></SET></BODY></FOR><RETURN from='renamed'/></workflow>
```


## Program walkthrough

1. First pass: copy `name` to `full_name`, then remove `name`.
2. Second pass with `FOR i = 1..3`: read the annotated fields and build `renamed/record[i]`.
3. `RETURN from='renamed'` returns the rebuilt records.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><record><full_name>Ada</full_name><age>36</age></record><record><full_name>Grace</full_name><age>45</age></record><record><full_name>Linus</full_name><age>55</age></record></result>
</expected>
```


## Key concepts

- `REMOVE` deletes a child element.
- Two passes avoid mutating the same container while iterating it.
- Indexed `FOR` can construct a new container by position.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
