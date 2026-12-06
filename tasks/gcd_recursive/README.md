# Recursive GCD

## Intent

Compute the greatest common divisor of 48 and 18 using a recursive rule.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `rules.xml` - reusable rules for this task.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><a>48</a><b>18</b></data>
```


## Program

```xml
<workflow name='gcd' version='1'><CALL rule='gcd' into='answer'><ARG name='a'><GET path='a'/></ARG><ARG name='b'><GET path='b'/></ARG></CALL><RETURN><GET path='answer'/></RETURN></workflow>
```


## Program walkthrough

1. The workflow calls rule `gcd` with `a` and `b` from input.
2. The rule returns `a` when `b == 0`.
3. Otherwise it calls itself with `b` and `a % b`.
4. The final result is stored in `answer` and returned.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>6</result>
</expected>
```


## Key concepts

- `xrules` define reusable, parameterized rules.
- `CALL rule=...` invokes a rule by name.
- `ARG` passes scalar values into the rule's parameters.
- Recursion is allowed through rule calls.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
