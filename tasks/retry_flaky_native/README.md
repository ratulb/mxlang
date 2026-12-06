# Retry a flaky native call

## Intent

Catch a native fault from Echo and retry with a successful payload.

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
<workflow name='retry' version='1'><TRY><BODY><INVOKE_STATIC name='Echo' into='result'><TEXT>&lt;payload&gt;&lt;mode&gt;fail&lt;/mode&gt;&lt;/payload&gt;</TEXT></INVOKE_STATIC></BODY><CATCH code='native'><INVOKE_STATIC name='Echo' into='result'><TEXT>&lt;payload&gt;&lt;mode&gt;ok&lt;/mode&gt;&lt;/payload&gt;</TEXT></INVOKE_STATIC></CATCH></TRY><SET path='status'><GET path='result'/></SET><RETURN><GET path='status'/></RETURN></workflow>
```


## Program walkthrough

1. `TRY` invokes Echo with mode `fail`.
2. Echo raises a native fault.
3. `CATCH code='native'` invokes Echo again with mode `ok`.
4. `status` is set from `result`.
5. `RETURN` returns the successful result payload.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>&lt;result&gt;ok&lt;/result&gt;</result>
</expected>
```


## Key concepts

- Native tool failures can be caught as `native` faults.
- `INVOKE_STATIC` evaluates its text expression to canonical XML for `$in`.
- A caught fault does not undo earlier successful writes, but none occurred here.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
