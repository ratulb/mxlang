# Primes below 20

## Intent

Find prime numbers from 2 through 19 by trial division.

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
<workflow name='primes' version='1'><FOR var='n'><FROM><NUM>2</NUM></FROM><TO><NUM>19</NUM></TO><BODY><SET path='prime'><TEXT>true</TEXT></SET><FOR var='d'><FROM><NUM>2</NUM></FROM><TO><NUM>4</NUM></TO><BODY><IF><LT><GET path='d'/><GET path='n'/></LT><THEN><IF><EQ><MOD><GET path='n'/><GET path='d'/></MOD><NUM>0</NUM></EQ><THEN><SET path='prime'><TEXT>false</TEXT></SET></THEN></IF></THEN></IF></BODY></FOR><IF><EQ><GET path='prime'/><TEXT>true</TEXT></EQ><THEN><APPEND path='primes' tag='item'><GET path='n'/></APPEND><PRINT><GET path='n'/></PRINT></THEN></IF></BODY></FOR><RETURN from='primes'/></workflow>
```


## Program walkthrough

1. Outer `FOR n = 2..19` visits each candidate.
2. `prime` starts `true`.
3. Inner `FOR d = 2..4` tests divisors; if `n % d == 0`, set `prime=false`.
4. If still prime, append `n` to `primes` and print it.
5. `RETURN from='primes'` returns the list.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><item>2</item><item>3</item><item>5</item><item>7</item><item>11</item><item>13</item><item>17</item><item>19</item></result>
</expected>
```


## Key concepts

- Nested loops can implement trial division.
- `MOD` tests divisibility.
- `APPEND` builds the result list.


## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
