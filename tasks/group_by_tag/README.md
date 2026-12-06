# Group records by tag

## Intent

Partition records of type `a` and type `b` into two named groups.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><record><type>a</type><value>1</value></record><record><type>b</type><value>2</value></record><record><type>a</type><value>3</value></record><record><type>b</type><value>4</value></record></data>
```


## Program

```xml
<workflow name='group' version='1'><SET path='group[1]/name'><TEXT>a</TEXT></SET><SET path='group[2]/name'><TEXT>b</TEXT></SET><FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>4</NUM></TO><BODY><IF><EQ><GET path='record[i]/type'/><TEXT>a</TEXT></EQ><THEN><COPY from='record[i]' to='group[1]'/></THEN><ELSE><COPY from='record[i]' to='group[2]'/></ELSE></IF></BODY></FOR><COPY from='group[1]' to='groups' as='group'/><COPY from='group[2]' to='groups' as='group'/><RETURN from='groups'/></workflow>
```


## Program walkthrough

1. Create `group[1]/name` as `a` and `group[2]/name` as `b`.
2. `FOR i = 1..4` visits every record by index.
3. `IF/EQ` compares `record[i]/type` to `a` or `b`.
4. `COPY from='record[i]' to='group[1]'` or `group[2]` appends the matching record.
5. `COPY ... as='group'` renames the grouped containers to `group` and appends them to `groups`.
6. `RETURN from='groups'` returns the whole `groups` subtree.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result><group><name>a</name><record><type>a</type><value>1</value></record><record><type>a</type><value>3</value></record></group><group><name>b</name><record><type>b</type><value>2</value></record><record><type>b</type><value>4</value></record></group></result>
</expected>
```


## Key concepts

- `FOR` evaluates its bounds once, then assigns the loop variable as data.
- `record[i]` uses a numeric sibling selector.
- `COPY as='tag'` renames the cloned root before appending.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
