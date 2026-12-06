# File transform

## Intent

Read a file, uppercase its contents, and write the result to another file.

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
<workflow name='file' version='1'><INVOKE_STATIC name='Fs.write' into='seed'><TEXT>&lt;payload&gt;&lt;path&gt;in.txt&lt;/path&gt;&lt;text&gt;hello&lt;/text&gt;&lt;/payload&gt;</TEXT></INVOKE_STATIC><INVOKE_STATIC name='Fs.read' into='raw'><TEXT>&lt;payload&gt;&lt;path&gt;in.txt&lt;/path&gt;&lt;/payload&gt;</TEXT></INVOKE_STATIC><SET path='line'><UPPER><GET path='raw'/></UPPER></SET><SET path='payload'><REPLACE><TEXT>&lt;payload&gt;&lt;path&gt;out.txt&lt;/path&gt;&lt;text&gt;@LINE@&lt;/text&gt;&lt;/payload&gt;</TEXT><TEXT>@LINE@</TEXT><GET path='line'/></REPLACE></SET><INVOKE_STATIC name='Fs.write' into='write_result'><GET path='payload'/></INVOKE_STATIC><SET path='written'><EQ><GET path='write_result'/><TEXT>&lt;result&gt;ok&lt;/result&gt;</TEXT></EQ></SET><RETURN><GET path='written'/></RETURN></workflow>
```


## Program walkthrough

1. `Fs.write` creates `in.txt` containing `hello`.
2. `Fs.read` reads `in.txt` into `raw`.
3. `UPPER` uppercases the text.
4. The payload template is filled with the uppercased line.
5. `Fs.write` writes `out.txt`.
6. `written` is true when the write result is `<result>ok</result>`.
7. `RETURN` returns `written`.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>true</result>
</expected>
```


## Key concepts

- `NativeCtx(base)` pins native file access to the task directory.
- `Fs.read` and `Fs.write` use XML payloads, not expression values.
- `REPLACE` can fill a template string.


## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
