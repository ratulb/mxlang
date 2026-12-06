# Slugify a title

## Intent

Trim a title, split it into words, join with hyphens, and lowercase it.

## Files

- `program.xml` - the workflow program.
- `input.xml` - initial data document.
- `expected.xml` - graded status, fault, and canonical result.

## Input

```xml
<data><title>  Hello Big World  </title></data>
```


## Program

```xml
<workflow name='slug' version='1'><SPLIT sep=' ' into='parts'><TRIM><GET path='title'/></TRIM></SPLIT><SET path='slug'><LOWER><JOIN path='parts' sep='-'/></LOWER></SET><RETURN><GET path='slug'/></RETURN></workflow>
```


## Program walkthrough

1. `<TRIM>` removes leading and trailing spaces from `title`.
2. `<SPLIT sep=' '>` splits the trimmed text into `parts/item` children.
3. `<JOIN path='parts' sep='-'>` joins the parts with `-`.
4. `<LOWER>` lowercases the joined string.
5. `<RETURN>` returns the slug.


## Output

The machine starts with the input document as scratch state. Statements mutate
that state and/or `$out`. The final `<RETURN>` makes `$out` the task result.

## Expected result

```xml
<expected status="SUCCESS">
  <result>hello-big-world</result>
</expected>
```


## Key concepts

- `TRIM` affects only leading/trailing spaces.
- `SPLIT` replaces the target's children with `<item>` elements.
- `JOIN` concatenates repeated children with a separator.

## Run

From the repository root:

```bash
pixi run test-tasks
```

The task runner executes every case in `tasks/MANIFEST`. It compares
status, fault code, and the canonicalized `<result>` subtree.
