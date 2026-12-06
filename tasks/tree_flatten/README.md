# Recursive tree flatten

## Intent

Flatten a nested tree of items into one text string.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `rules.xml` - reusable rules for this task.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><tree><item>a</item><item><item>b</item><item>c</item></item></tree></data>
```


## Program

```xml
<workflow name='tree_flatten' version='1'><CALL rule='walk' in='tree' into='flat'/><RETURN><GET path='flat'/></RETURN></workflow>
```


## Program walkthrough

1. The workflow calls rule `walk` with `tree` as `$in`.
2. If the current node has an `item` child, initialize `text` and recursively call `walk` on each child.
3. Concatenate each recursive result into `text`.
4. Otherwise return the node's direct text.
5. `RETURN` returns the flattened string.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>abc</result>
</expected>
```


## Key concepts

- `CALL rule ... in='tree' into='flat'` clones a subtree into the rule's `$in`.
- Recursive rules can traverse nested XML.
- `$in` is read-only inside the rule.


## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
