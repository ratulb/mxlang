# Template fill

## Intent

Replace a `{name}` placeholder with a value.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><template>Hello {name}</template><name>Ada</name></data>
```


## Program

```xml
<workflow name='template' version='1'><SET path='message'><REPLACE><GET path='template'/><TEXT>{name}</TEXT><GET path='name'/></REPLACE></SET><RETURN><GET path='message'/></RETURN></workflow>
```


## Program walkthrough

1. `<REPLACE>` searches `template` for `{name}`.
2. The replacement text comes from `name`.
3. The result is stored in `message`.
4. `<RETURN>` returns the filled message.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>Hello Ada</result>
</expected>
```


## Key concepts

- `REPLACE` performs literal text replacement.
- `GET` supplies both the source template and replacement value.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
