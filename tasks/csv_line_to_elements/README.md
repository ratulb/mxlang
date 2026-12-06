# CSV to named fields

## Intent

Split a comma-separated line and assign each field to a named output element.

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
<workflow name='csv' version='1'><SPLIT sep=',' into='field'><TEXT>Ada,42,admin</TEXT></SPLIT><SET path='user/name'><GET path='field/item[1]'/></SET><SET path='user/age'><GET path='field/item[2]'/></SET><SET path='user/role'><GET path='field/item[3]'/></SET><RETURN from='user'/></workflow>
```


## Program walkthrough

1. `SPLIT` creates `field/item[1..3]`.
2. Three `SET` statements copy fields into `user/name`, `user/age`, and `user/role`.
3. `RETURN from='user'` returns the constructed subtree.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><name>Ada</name><age>42</age><role>admin</role></result>
</expected>
```


## Key concepts

- Indexed paths such as `field/item[1]` read sibling elements.
- `SET` creates missing intermediate elements.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
