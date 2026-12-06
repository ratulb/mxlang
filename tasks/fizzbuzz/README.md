# FizzBuzz

## Intent

Generate FizzBuzz for 1 through 15 as one string.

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
<workflow name='fizzbuzz' version='1'><SET path='out'><TEXT></TEXT></SET><FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>15</NUM></TO><BODY><IF><EQ><MOD><GET path='i'/><NUM>15</NUM></MOD><NUM>0</NUM></EQ><THEN><SET path='out'><CONCAT><GET path='out'/><TEXT>FizzBuzz</TEXT></CONCAT></SET></THEN><ELSE><IF><EQ><MOD><GET path='i'/><NUM>3</NUM></MOD><NUM>0</NUM></EQ><THEN><SET path='out'><CONCAT><GET path='out'/><TEXT>Fizz</TEXT></CONCAT></SET></THEN><ELSE><IF><EQ><MOD><GET path='i'/><NUM>5</NUM></MOD><NUM>0</NUM></EQ><THEN><SET path='out'><CONCAT><GET path='out'/><TEXT>Buzz</TEXT></CONCAT></SET></THEN><ELSE><SET path='out'><CONCAT><GET path='out'/><GET path='i'/></CONCAT></SET></ELSE></IF></ELSE></IF></ELSE></IF></BODY></FOR><PRINT><GET path='out'/></PRINT><RETURN><GET path='out'/></RETURN></workflow>
```


## Program walkthrough

1. `out` starts empty.
2. `FOR i = 1..15` visits each number.
3. Nested `IF` checks divisibility by 15, 3, and 5.
4. `CONCAT` appends `FizzBuzz`, `Fizz`, `Buzz`, or the number.
5. `PRINT` writes the result to the output buffer.
6. `RETURN` returns the same string.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>12Fizz4BuzzFizz78FizzBuzz11Fizz1314FizzBuzz</result>
</expected>
```


## Key concepts

- `MOD` computes remainders.
- `CONCAT` builds strings incrementally.
- `PRINT` records output but does not change `$out`.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
