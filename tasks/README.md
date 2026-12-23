# Task corpus primer

This directory contains small, self-contained programs in the mxlang XML
workflow language. Each subdirectory is one task with `program.xml`,
`input.xml`, optional `rules.xml`, and `expected.xml`.

## Language primer

Uppercase tags are code. Lowercase tags are declarations. Any other tag is
data.

A workflow is an XML document:

```xml
<workflow name='example' version='1'>
  ...
</workflow>
```

A rule library is an `<xrules>` document containing `<xrule name='...' params='...'>`
bodies.

### Scopes

Each running unit has four documents:

- scratch state: writable; a path with no root addresses it.
- `$in`: read-only input.
- `$msg`: read-only message headers.
- `$out`: writable result.

`$in` and `$msg` are read-only. Writing them faults `static`.

### Expressions

Expressions are XML subtrees and yield scalar values:

- `<GET path='p'/>` reads direct text.
- `<NUM>...</NUM>` is an integer or float literal.
- `<TEXT>...</TEXT>` is text.
- `<ADD>`, `<SUB>`, `<MUL>`, `<DIV>`, `<MOD>`, `<QUOT>` perform arithmetic.
- `<EQ>`, `<NE>`, `<GT>`, `<LT>`, `<GE>`, `<LE>` compare.
- `<AND>`, `<OR>`, `<NOT>` implement logic.
- `<CONCAT>`, `<TRIM>`, `<UPPER>`, `<LOWER>`, `<REPLACE>`, `<SUBSTR>`, ... manipulate text.
- `<EXISTS path='p'/>` tests whether a path exists.
- `<COUNT path='p'/>` counts direct element children.
- `<TO_FLOAT>`, `<FLOOR>`, `<CEIL>`, `<ROUND>`, `<TRUNC>` convert or round numbers.

### Statements

- `<SET path='p'>expr</SET>` writes a scalar.
- `<IF>expr<THEN>...</THEN><ELSE>...</ELSE></IF>` branches.
- `<WHILE>expr<BODY>...</BODY></WHILE>` loops while true.
- `<FOR var='i'><FROM>..</FROM><TO>..</TO><BODY>...</BODY></FOR>` counts inclusively.
- `<FOREACH var='x' path='p'><BODY>...</BODY></FOREACH>` snapshots children and visits them.
- `<TRY><BODY>...</BODY><CATCH code='...'>...</CATCH><FINALLY>...</FINALLY></TRY>` handles catchable faults.
- `<RETURN>expr</RETURN>` or `<RETURN from='p'/>` writes `$out`.
- `<CALL rule='name' in='path' into='path'>` invokes an xrule.
- `<SEND to='...' type='...'>expr</SEND>` yields a message effect.
- `<INVOKE_STATIC name='...' into='path'>expr</INVOKE_STATIC>` calls a native tool.
- `<COPY from='a' to='b' as='tag'/>` clones an element.
- `<APPEND path='p' tag='t'>expr</APPEND>` appends `<t>text</t>`.
- `<REMOVE path='p'/>` deletes an element.
- `<SPLIT sep='s' into='p' tag='t'>expr</SPLIT>` splits text into repeated children.
- `<FAIL><TEXT>code</TEXT><TEXT>message</TEXT></FAIL>` raises a catchable fault.

### Paths

Paths use `/` between steps. A bare name addresses a child. `name[n]` selects
the nth same-named sibling. `name[path]` selects by a runtime index. Roots are
`$in`, `$out`, `$msg`, and `$this`; a missing root means scratch state. `$in`
and `$msg` are read-only. A final `@attr` step reads an attribute.

### Rules

```xml
<xrules>
  <xrule name='gcd' params='a b'>
    ...
  </xrule>
</xrules>
```

`CALL rule='gcd'` invokes the rule. `ARG name='a'` passes a value. A rule has
its own scratch document and cloned `$in`.

### Graph mode

If a workflow contains `<start>`, `<node>`, `<decision>`, or `<end>`, it runs in
graph mode. `<next node='name'/>` transitions between nodes.

### Grading

`tools/task_runner.mojo` reads `tasks/MANIFEST`, runs each case with
`CAP_ALL`, and compares status, fault code, and canonical `<result>`. Scratch
variables do not affect grading. Run all cases with:

```bash
pixi run test-tasks
```

Regenerate expected files only with explicit approval:

```bash
pixi run tasks-update
```
