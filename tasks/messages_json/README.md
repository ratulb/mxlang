# Messages as JSON

## Intent

Build a typed JSON array from XML objects and stringify it.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><src><one jt='object'><_ jk='role' jt='string'>system</_><_ jk='content' jt='string'>you are helpful</_></one><two jt='object'><_ jk='role' jt='string'>user</_><_ jk='content' jt='string'>hello</_></two><three jt='object'><_ jk='role' jt='string'>assistant</_><_ jk='content' jt='string'>hi</_></three></src><messages jt='array'/></data>
```


## Program

```xml
<workflow name='messages_json' version='1'><COPY from='src/one' to='messages' as='item'/><COPY from='src/two' to='messages' as='item'/><COPY from='src/three' to='messages' as='item'/><INVOKE_STATIC name='Json.stringify' from='messages' into='json'/><RETURN><GET path='json'/></RETURN></workflow>
```


## Program walkthrough

1. Three source objects are copied into `messages` as `item` children.
2. `Json.stringify` runs with `from='messages'`, so the array subtree becomes `$in`.
3. The canonical JSON text is stored in `json`.
4. `RETURN` returns the JSON string.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>[{"role":"system","content":"you are helpful"},{"role":"user","content":"hello"},{"role":"assistant","content":"hi"}]</result>
</expected>
```


## Key concepts

- `COPY ... as='item'` renames cloned roots.
- `INVOKE_STATIC ... from='path'` uses a subtree as native input.
- `jt` and `jk` encode JSON types and object keys in XML.


## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
