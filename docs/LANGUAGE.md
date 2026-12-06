> **Scope note:** this document was inherited from `mxcore`. `mxlang` implements
> only the pure interpreter (Workflow + XRules + Effect). Sections describing
> actors, services, persistence, or `<db>` statements are historical and are
> being trimmed; the current surface is described in `README.md`.

> **Superseded status note:** this is an inherited shipped-seed reference. The
> legacy `Program`/`Machine`/`Frame`/`Control` engine, graph mode, the rules
> document, and `SEND` are removed from `mxlang`. Treat statements about those
> as historical; `mxcore/docs/VISION.md`, `mxlang/docs/ARCHITECTURE.md`, and
> `mxlang/docs/DESIGN.md` describe the current target kernel.

# LANGUAGE.md

**mxlang language, v0 draft (L0)**

- **Status:** Normative draft for the core language: documents, tag classes, values, paths, statements, expressions, rules, the step machine, the effects boundary, static validation and versioning.
- **Out of scope here:** actors, mailboxes, supervision, durability, transport. Those stay in `DESIGN.md` and build on this file.
- **Relation to other docs:** `DESIGN.md` sets direction; this file pins the semantics the interpreter MUST implement. Where they differ, this file wins for L0 and `DESIGN.md` should be updated to match. `THESIS.md` is historical.
- **Rule of the document:** every claim is tagged **Decided** (author's call), **Proposed** (recommendation, open to change) or **Open** (unresolved). MUST / SHOULD are used in the usual sense.

---

## 1. Layers

| Layer | Contents | Status |
|---|---|---|
| L0 | this file: blocks, expressions, rules, machine, effects boundary, validation | being specified |
| L1 | named nodes and graphs: `start`, `node`, `next`, `end`, `decision`, `wait`, `fork`, `join`, `sub_workflow` | later (DESIGN M2) |
| L2 | actors: messages, mailboxes, scheduler, supervision, journal | later (DESIGN M3-M5) |
| L3 | transport and broader native interop | later (DESIGN M6-M7); minimal `INVOKE_STATIC` shipped in L0 |

L0 is a complete little language on its own: a program is a block of statements run by a step machine over a data document. Everything above it is added by new tags in the schema, never by changing the machine's contract.

---

## 2. Tag classes and the casing rule

### 2.1 The rule

**Decided.** Code tags (operations and their clause tags) are **capitalised**. They are never lowercase. Lowercase spellings (`if`, `then`, `else`, `while`, `for`, `return`, `try`, ...) are Mojo keywords and collide in handler names, op constants, generated code and error text.

**Decided.** The code/data boundary is mechanical: **a tag is code if and only if its first byte is `A`-`Z`.** Anything else is a declaration or data. xmlform's name grammar (`[A-Za-z_][A-Za-z0-9_.-]*`) needs no change. xmlform rejects XML namespaces, so a prefix cannot draw this line; case does.

**Open.** Canonical spelling: `<IF><THEN>` (UPPERCASE) or `<If><Then>` (PascalCase).

Recommendation: **UPPERCASE.**

- It matches `DESIGN.md` 4.1 and the existing op-constant style (`S_IF`, `E_ADD`).
- PascalCase tags such as `Set` collide with Mojo standard-library type names (`Set`, `List`, `Dict`, `Optional`) wherever a tag name is turned into an identifier.
- One spelling per tag keeps documents diffable and the whitelist exact.

The loader accepts exactly one spelling per tag. The other is rejected with a "did you mean" hint. Switching is a one-table change in the schema (section 11). This document uses UPPERCASE.

### 2.2 Classes

| Class | Spelling | Examples | Executes? |
|---|---|---|---|
| Operation | capitalised | `SET`, `IF`, `ADD`, `GET`, `CALL` | yes (as a statement or as an expression) |
| Clause | capitalised | `THEN`, `ELSE`, `BODY`, `FROM`, `TO`, `ARG` | no; valid only inside named parents |
| Declaration | lowercase | `workflow`, `xrules`, `xrule`; later `node`, `next`, `service`, `actor` | no; it names or structures things |
| Data | anything, inert | `order`, `total` | never |

Casing only draws the code/data line. Whether a capitalised tag is an operation or a clause, and where it may appear, comes from the schema table (section 11), not from its spelling.

### 2.3 Attributes

**Proposed.** Attribute names on code and declaration tags are lowercase and listed in the schema. An attribute not listed for its tag is rejected, except `id` (section 3.3), which is allowed on every statement.

---

## 3. Documents

### 3.1 Program document

**Decided** (from M0). Root element `<workflow>`. Its element children form a **block** of statements.

**Proposed.** Optional attributes `name` and `version` (a positive integer in text form). They become required when a workflow is loaded as part of a service (L2).

### 3.2 Rule document

**Proposed** (DESIGN 6). Root element `<xrules>`. Each child is `<xrule name="..." params="a b c">` whose element children form a block. Rule names are unique within a document. `params` is a space-separated list of distinct names, each valid as a path step (section 5.2).

An optional `effects` attribute lists the effects the rule body may perform. The v1 enforced values are `db-read` and `db-write`; `send` and `invoke` are reserved for the later rollout. A rule that performs a DB operation MUST declare the matching effect, and a rule that calls another effectful rule MUST declare the callee's set transitively (section 8.5, DESIGN §19.0.2).

### 3.3 Statement ids

**Proposed.** Any statement may carry `id="..."`. Ids MUST be unique within a document and are used in fault locations and in frame addresses in snapshots. Without an `id`, the binder derives a compact-subtree fingerprint plus a positional path (for example `2/1/3`). The fingerprint lets an edit preserve a live frame when identical statements move; the path is the fallback and is stable only within one program version, which is enough because instances pin a version (section 10).

### 3.4 Data document

A **data document** is a plain XMLform tree (root name irrelevant, `data` by convention). Each execution scope has its own (section 5.1). Data documents hold text only (section 4.2). Hosts load them with `parse_data_xml()`, which parses with `Limits.keep_whitespace=True`, so whitespace-only text nodes are preserved. Program and rule documents use the default limits and still drop whitespace-only text nodes.

### 3.5 Response document

**Decided.** A caller-visible result is a standalone XMLform document with root `<RESPONSE>`:

```xml
<RESPONSE status="SUCCESS" corr="c1">
  <meta steps="3" expr="2"/>
  <payload><result>...</result></payload>
</RESPONSE>

<RESPONSE status="FAILURE" corr="c1">
  <error code="path" message="undefined path" line="0" col="0" tag=""/>
</RESPONSE>
```

- `status` is exactly `SUCCESS` or `FAILURE`.
- `corr` is present and is copied from the request that caused the response; the CLI uses an empty token.
- On `SUCCESS`, `<payload>` contains exactly one `<result>` whose contents are the machine's `$out`. There are no `<output>` or `<data>` children.
- On `FAILURE`, `<error>` carries the stable fault code and message plus `line`, `col` and `tag`, and `<payload>` is absent.
- The same envelope shape is used on success and on fault.

**Decided.** The invoker receives a standalone XMLform document, not a handle into actor state. A responder may build the envelope text in its own data document; the host helper parses and validates the outer envelope and returns a clone. The caller never reads the responder's data directly.

---

## 4. Values

### 4.1 Kinds

**Decided.** Four kinds: **TEXT**, **INT**, **FLOAT** and **BOOL**. FLOAT is IEEE-754 binary64 (Mojo `Float64`). There is no null. Floats are a must-have, so they are part of L0, not a later layer. There is no tree-valued `Value`: XMLform payloads and results cross the effect boundary in an `EffectResult`, which carries either a scalar `Value` or a tree `XMLform`, not as expression values.

### 4.2 Storage versus evaluation

Data documents store text. Typing happens at evaluation:

- `GET` yields TEXT.
- `NUM` yields INT or FLOAT, by the form of its text (4.3).
- Comparisons and logic yield BOOL.
- `COUNT` yields INT: the number of direct ELEMENT children of the addressed container.
- `SET` stores the canonical text of a value: INT as decimal without leading zeros, FLOAT in its canonical form (4.5), BOOL as `true` / `false`, TEXT as is.

The structured-data statements `COPY`, `APPEND`, `REMOVE` and `SPLIT` mutate the
data document directly. They do not make subtrees into expression values; no
tree-valued `Value` is introduced.

A caught fault is available as TEXT at `err/code`, `err/message`,
`err/detail`, `err/line`, `err/col`, and `err/tag` in the current data
document.

String expressions produce TEXT, BOOL or INT. `CHAR code="..."`
produces the one-codepoint TEXT for that code (section 7). `LEN`, `SUBSTR` and
`INDEX_OF` count Unicode codepoints, not bytes or grapheme clusters. `SUBSTR` and
`INDEX_OF` are 1-based; `INDEX_OF` returns `0` when absent. Other string
operations work on decoded UTF-8 text.

### 4.3 Conversions

**Proposed.** Conversions happen by operation, never ambiently.

- **Number from TEXT.** ASCII whitespace is stripped, then the rest MUST match one of two grammars:
  - An **INT** is `[+-]? digit+` (leading zeros allowed).
  - A **FLOAT** is `[+-]? ( digit+ '.' digit* | '.' digit+ | digit+ ) ( [eE] [+-]? digit+ )?` and MUST contain a `.` or an exponent (otherwise it is an INT).

  Nothing else is accepted: no `nan`, `inf`, hex floats, digit separators or locale forms. A TEXT that matches neither raises `type`. An INT outside signed 64-bit raises `arith`, and so does a FLOAT that overflows to infinity. The same two grammars decide the kind of a `NUM` literal, at load time (section 7).
- **BOOL from TEXT.** Exactly `true` or `false` (lowercase), else `type`. There is no truthiness for integers or empty strings.
- `ADD SUB MUL GT LT GE LE` take numbers (INT or FLOAT; TEXT is coerced as above). If either operand is FLOAT, the operation is done in FLOAT and the result is FLOAT, with the INT operand converted to the nearest FLOAT (ties to even). Otherwise it is done in INT.
- `DIV` and `MOD` take INT operands only; a FLOAT raises `type`. `QUOT` (true division) takes numbers and always yields FLOAT.
- `TO_FLOAT`, `FLOOR`, `CEIL`, `ROUND` and `TRUNC` convert between kinds (4.5).
- `AND OR NOT` take BOOL operands.
- `CONCAT` takes any kind and renders INT as decimal and BOOL as `true` / `false`.
- `EQ NE`: if either operand is a number (INT or FLOAT), both are compared numerically (the other operand is coerced from TEXT, and `type` is raised if it cannot be). Comparing an INT with a FLOAT is **exact**, not done through a lossy conversion, so `9007199254740993` is not equal to `9007199254740992.0`. If both are BOOL, they are compared as BOOL. Otherwise both are compared as TEXT, byte for byte.

*Change from M0:* M0 compares two TEXT values numerically when both happen to parse as integers, so the ids `"007"` and `"7"` compare equal. Under this spec they stay different. Comparing a stored value with a literal still works: `EQ(GET n, NUM 5)` is true for `"05"` and for `"5.0"`.

### 4.4 Integer arithmetic

**Proposed.** INT is signed 64-bit and **checked**: overflow raises `arith`. M0 does not check.

- `DIV` is floor division and `MOD` is floor modulo (the result takes the sign of the divisor), so `a == (a DIV b) * b + (a MOD b)` always holds.
- `b == 0` raises `arith`.
- `MIN_INT DIV -1` raises `arith`.

| a | b | a DIV b | a MOD b |
|---|---|---|---|
| 7 | 2 | 3 | 1 |
| -7 | 2 | -4 | 1 |
| 7 | -2 | -4 | -1 |
| -7 | -2 | 3 | -1 |

### 4.5 Floating point

**Proposed.**

- **Arithmetic.** IEEE-754 binary64, round to nearest, ties to even. `ADD`, `SUB`, `MUL` and `QUOT` are correctly rounded, and each is rounded on its own, never fused. An interpreter that evaluates one operation at a time does this naturally; an implementation MUST NOT contract operations across tags.
- **No NaN, no infinity.** An operation that would produce NaN or an infinity raises `arith`: `QUOT` by zero (including `0.0` by `0.0`), overflow (`1e308` times `10`), and so on. FLOAT values are therefore totally ordered, `EQ` is reflexive, and every FLOAT has a text form that parses back. Negative zero is kept, equals `0.0`, and renders as `-0.0`.
- **Canonical text.** The shortest decimal string that parses back to the same binary64 value, laid out like Python's `repr`:
  - positional notation when `1e-4 <= |x| < 1e16` (and for zero), always with a `.` and at least one digit after it (`3.0`, `0.1`, `2.5`);
  - exponent notation otherwise, with a sign and at least two exponent digits (`1e+20`, `1.5e-07`).

  Text to FLOAT to text is therefore stable, and FLOAT to text to FLOAT is bit-exact.
- **Conversions.**
  - `TO_FLOAT(x)` turns a number into a FLOAT.
  - `FLOOR`, `CEIL`, `TRUNC` and `ROUND` take a number and yield an INT (an INT operand is returned unchanged). `ROUND` rounds ties to even.
  - A result outside signed 64-bit raises `arith`.
- **Integers where it matters.** `DIV`, `MOD` and `FOR` bounds are INT; a FLOAT there raises `type`. A FLOAT-stepped loop is written with `WHILE`.
- **Determinism.** `+ - * /` and the conversions above give identical results on every conforming platform, so a journal replay on another node reproduces them (DESIGN 10). L0 has no transcendental functions: `libm` results differ between platforms and would break replay. **Open:** a math library (`SQRT`, `POW`, `EXP`, `LOG`, trigonometry) with an explicit determinism policy, for example one bundled, fixed implementation.

### 4.6 TEXT

UTF-8. No implicit trimming anywhere except when parsing a number.

**Decided (shipped).** XMLform has one central text-validity invariant: every
stored string and every parsed source MUST be valid XML text. That means
well-formed UTF-8, no raw C0 controls except tab, LF and CR, no UTF-8 encoding
of a surrogate codepoint, and no U+FFFE or U+FFFF. Whitespace-only text is
valid.

The invariant is enforced at both boundaries. A mutation/store boundary (such
as `setText`, an attribute, or a name) rejects invalid bytes with a
type-classified error (`type: control character not allowed` or
`type: invalid XML character`). A parse boundary rejects invalid source with a
positional `line:col:` parse error using those same messages.

---

## 5. Data documents and paths

### 5.1 Scope documents

**Shipped** (Phase 9U clean break).

- Every scope has four XMLform documents: writable scratch state, read-only `$in`, read-only `$msg`, and writable `$out`.
- Workflow statements run against the instance's state document. The host may replace `$in`/`$msg` with `Machine.set_scope()`.
- An xrule body gets a fresh scratch document, a fresh empty `$msg`, and `$in` cloned from the caller's `CALL in="path"` subtree. Without `CALL in`, the rule has an empty `$in`.
- `RETURN` writes the unit's `$out`; `CALL into` grafts that `$out` into the caller's scratch or `$out`.
- A statement never sees another unit's scope documents. Root selectors are the only way to address the non-scratch documents.

Because scopes are separate documents and `$in`/`$msg` are read-only, a path cannot escape or mutate its input envelope.

### 5.2 Path grammar

**Shipped.**

```
path := root? rest?
root := '$in' | '$out' | '$msg' | '$this'
rest := step ('/' step)*
step := name | name '[' selector ']' | '@' attr | name '@' attr
name := XML name as accepted by xmlform
selector := positive integer | data path
data path := path evaluated in the current data document
```

A path with no root addresses scratch. A bare root addresses the root element; `$this` is an alias for scratch. `$in` and `$msg` are read-only, and attempts to write them fault `static`; `$out` is writable. A root prefix requires `/` before `rest`.

A final path step may read one attribute with `@attr` or `name/@attr`. Attribute
paths are read-only: `GET` and `EXISTS` may use them, but `SET`, `COPY`,
`APPEND`, `REMOVE`, `SPLIT`, `CALL in`, `FOREACH path`, and indexed writes
reject them.

A numeric selector is 1-based among same-named siblings. A non-numeric selector
is resolved at run time by reading that path from the data document and parsing
its direct text as a positive integer. A `FOR` loop variable is stored as a data
child, so `item[i]` and `group[i]/item[j]` are valid indexed paths. The selector
path itself may contain indexed steps, as in `group[record[i]/type]`.

Not allowed: `.`, `..`, `*`, `//`, predicates, absolute paths. Selector paths
are validated at load time; the selected value is resolved at run time. Richer
queries through `xmlform.find` remain reserved for `QUERY`.

### 5.3 Reads

`GET path="p"` returns the element's direct text (`XMLform.text()`), or the
named attribute's value when the final step is an `@attr` path. An element with
children but no text yields the empty string. A missing path or attribute raises
`path` unless the tag carries a `default` attribute, in which case the default is
returned as TEXT.

`EXISTS path="p"` returns BOOL. For an `@attr` final step it reports whether
that attribute exists.

### 5.4 Writes

`SET path="p"` creates missing steps and replaces the target element's direct text. `name[n]` may address an existing sibling or the next one (count + 1). Anything further raises `path`.

### 5.5 Structured values

Values crossing an expression `ARG`, a `RETURN` or a `SET` remain scalars. The
data document itself may contain subtrees, and four operations address them:

- `COUNT path="p"` is an expression returning the number of ELEMENT children of
  `p`. An existing container with zero children returns `0`. A missing path
  faults `path` unless `default="n"` is present; the default MUST be an INT
  literal and is returned as an INT.
- `FOREACH var="v" path="p"` snapshots the ELEMENT children of container `p` at
  loop entry. For each child it replaces the contents of `v` with a clone of
  that child, preserving `v`'s element tag, then runs `BODY`. Mutations to `p`
  inside the body do not change the remaining iterations. After the loop, `v`
  holds the last bound child's contents; with an empty container, `v` is
  untouched.
- `COPY from="a" to="b"` appends a deep clone of element `a` as a child of `b`.
  With `as="tag"`, the cloned root is renamed to `tag` before it is appended;
  `tag` MUST be a valid xmlform name. Missing steps of `b` are created. The
  source node count is charged once.
- `APPEND path="p" tag="t"` evaluates its one expression child and appends
  `<t>text</t>` as a child of `p`. Missing steps of `p` are created.
- `REMOVE path="p"` deletes element `p` from its parent. Removing the state
  document root faults `path`.
- `SPLIT sep="s" into="p"` or `SPLIT into="p"` with a `SEP` clause evaluates
  its one expression child and replaces the children of `p` with one child per
  split part. `tag` names that child (default `item`). The separator may be a
  static `sep` attribute or one expression in `SEP`; an empty separator is a
  static or runtime `type` fault. `COUNT p` returns the part count;
  `GET p/tag[n]` reads one part.

### 5.6 JSON trees (shipped)

**Decided (Phase 7).** JSON lives in the data document as an XMLform tree; there
is no JSON `Value` kind and `Value` stays scalar. Every typed node carries a
`jt` type attribute, and each object member carries `jk` for its key:

| JSON value | XMLform encoding |
|---|---|
| object | `<node jt="object"><_ jk="key" jt="...">value</_>...</node>` |
| array | `<node jt="array"><item jt="...">value</item>...</node>` |
| string | `jt="string"`, decoded text inline |
| number | `jt="number"`, verbatim JSON number lexeme inline |
| bool | `jt="bool"`, `true` or `false` inline |
| null | `jt="null"`, empty text and no element children |

The types are `object`, `array`, `string`, `number`, `bool` and `null`. Object
and array members keep document order: `<_ jk='key'>` children for objects,
`<item>` children for arrays. Leaf values sit inline on the typed child, not in
a nested text element. At the mxtree API boundary `Json.parse` roots at
`<json>`; the mxcore native grafts into the `into` target and keeps that tag
(section 9.7). `Json.stringify` accepts any root carrying `jt`. The stringifier
ignores whitespace-only direct text on containers and emits compact,
document-ordered, raw UTF-8 text.

---

## 6. Statements

A **block** is an ordered list of statements, run in order. Each statement execution is one step (section 9).

| Tag | Shape | Semantics |
|---|---|---|
| `SEQ` | children: statements | Groups statements. No effect beyond grouping (useful for `id`s and edits). |
| `SET` | `path`; one expression child | Evaluate the expression, then write it (section 5.4). |
| `PRINT` | one expression child | Append the rendered text to the machine's output buffer. **Open:** becomes a `LOG` effect in L2. |
| `IF` | expression, `THEN`, optional `ELSE` | Evaluate the BOOL condition. Run `THEN` if true, else `ELSE` if present, else nothing. |
| `WHILE` | expression, `BODY` | Evaluate the BOOL condition before the first pass and after each pass; run `BODY` while true. |
| `FOR` | `var`; `FROM`, `TO`, `BODY` | Evaluate `FROM` and `TO` once at entry (INT). If `FROM > TO`, run nothing. Otherwise for each `i` from `FROM` to `TO` inclusive: `SET var` to `i`, then run `BODY`. |
| `FOREACH` | `var`, `path`; `BODY` | Snapshot the ELEMENT children of the container at `path`, then run `BODY` once per child with `var` bound to a clone of that child's contents (section 5.5). |
| `COPY` | `from`, `to`, optional `as` | Append a deep clone of the element at `from` under `to`, creating missing steps of `to`; with `as`, rename the clone's root before append. |
| `APPEND` | `path`, `tag`; one expression child | Append `<tag>text</tag>` under `path`, creating missing steps. |
| `REMOVE` | `path` | Delete the element at `path` from its parent. |
| `SPLIT` | `sep` or `SEP`, `into`, optional `tag`; one expression child | Split the evaluated text on the static or expression separator and replace `into` with repeated `<tag>` children (default `item`). |
| `FAIL` | two expression children: code, message | Raise a catchable fault with that code and message. |
| `TRY` | `BODY`, `CATCH`*, optional `FINALLY` | Run `BODY`; on a catchable fault run the first `CATCH` whose `code` matches. `FINALLY` runs after the body or handler, and before an uncaught catchable fault propagates. |
| `BREAK` | empty | Leave the innermost loop of the current frame. |
| `CONTINUE` | empty | Skip to the next pass of the innermost loop (`WHILE` re-tests; `FOR` takes the next value). |
| `RETURN` | optional `from`, optional expression | Write `$out` from `from="path"` or one expression. Bare `RETURN` keeps the current `$out`; a top-level bare `RETURN` is a static error. Ends the current unit. |
| `HALT` | empty | End the whole machine, all frames, normally. |
| `CALL` | `rule`, optional `in` and `into`; `ARG` children | Call an xrule (section 8). `in` clones a subtree into the callee's `$in`. |
| `SEND` | `to`, `type`, optional literal `corr`; one expression child | Evaluate the child to canonical text and yield a `<message>` effect. `corr` is copied literally. `into` and `REPLY` are removed. |
| `INVOKE_STATIC` | `name`, `into`, optional `id` and `from`; `E?` (zero or one expression child) | Either evaluate the child exactly once to canonical text and parse it as one XML document, or take `from="path"` and clone that subtree; both become the tool's `$in`, charge nodes once, and serialize into `<invoke id name><in>...</in></invoke>`. The two input sources are mutually exclusive and one is required. Tools write `$out`; on resume, a scalar result's canonical text is written at `into`, and a tree result is grafted there (section 9.7). `name` binds through a compile-time invokable registry, never runtime reflection or name lookup. |

Clause tags: `THEN`, `ELSE`, `BODY`, `FROM`, `TO` each hold a block, except `FROM` and `TO`, which hold exactly one expression. `ARG` holds exactly one expression; `tree="path"` is removed.

**FOR details** (M0 behaviour, now specified):

- The counter and end bound live in the frame. Assigning to `var` inside `BODY` does not change the iteration.
- After the loop, `var` holds the last value assigned. With an empty range, `var` is untouched.
- `FROM` and `TO` are captured at entry. An edit to them affects the loop the next time it is *entered*. `WHILE` conditions are re-read on every pass, so an edit to a condition takes effect on the next pass.

**FOREACH details:**

- The child snapshot is taken at entry; edits to the container or its children
  during the loop do not change the remaining iterations.
- Each iteration clones one snapshot child's contents into `var`, preserving
  `var`'s own tag. Assignments to `var` inside `BODY` affect only that iteration
  until the next binding.
- `BREAK`, `CONTINUE` and frames behave as they do for `FOR`.

**Static containment** (checked at load, section 11):

- `BREAK` and `CONTINUE` are valid only lexically inside a `BODY` of `WHILE`, `FOR` or `FOREACH`, and never across an xrule boundary. They may sit inside `THEN` / `ELSE` / `SEQ` within that body.
- `RETURN` is valid at top level and inside an xrule body, but must have `from` or an expression at top level.

**Effect statements (Proposed, not shipped).** These are deliberately absent from the current schema until their contracts are fixed:

| Tag | Shape | Semantics |
|---|---|---|
| `RECEIVE` | `corr`, `into` | Suspend until a message with that correlation token arrives; resume by writing the message payload at `into`. Pattern matching is a later, separate decision and does not require `mojo-regex` in mxcore. |

**Database statements (shipped, DESIGN §19).** DB access is one typed `db` effect, never a synchronous native and never raw SQL. `SCHEMA` and `DOC` are expression children whose value MUST resolve statically at load; structural targets and modes stay attributes. Value operands (`KEY`, `LIMIT`, `AFTER`, `EXPECT_REV`, `FROM`) are child expressions.

| Tag | Shape | Semantics |
|---|---|---|
| `GET_DOCUMENT` | `into`, optional `found_into`, `rev_into`; `missing`; `SCHEMA`, `DOC`, `KEY` children | Read one document. The body is grafted at `into` with no injected attributes. `found_into` receives `true`/`false`; `rev_into` receives the canonical revision (`0` when missing). Default missing is a non-fault `found=false`; `missing="fault"` yields `native`/`missing`. `found_into` is required unless `missing="fault"`. |
| `PUT_DOCUMENT` | `EXPECT_REV`, `SCHEMA`, `DOC`, `FROM` children; optional `blind="true"` | Write one document as a one-op transaction. `EXPECT_REV` is required: `0` creates, a prior `rev` updates with compare-and-swap. `FROM` is an expression yielding the document tree. The resulting revision is written to `$this/db/rev`. `blind="true"` is an explicit maintenance opt-out and is never safe after an `indeterminate` result. |
| `SCAN` | `into`, optional `bodies`; `SCHEMA`, `DOC`, `LIMIT`, `AFTER` children | Bounded keyset page in canonical bytewise key order. Absent `AFTER` starts at the first page; a present empty or non-canonical `AFTER` is a `type` fault. `LIMIT` is a static positive integer (default 100, hard max 1000). `bodies="false"` returns keys and revisions only. Result metadata is `<more>` and, only when true, `<next>`; then one `<row key="..." rev="...">` per document. A byte-capped page truncates with `more=true` and `next` set to the last returned key. |
| `REFERRERS` | `into`, required `via`; `SCHEMA`, `DOC`, `KEY`, `LIMIT`, optional `AFTER` children | Reverse-link page. `DOC` names the referring document type and `via` its link member; `KEY` is the target key. Returns the same `<more>`/`<next>`/`<row key="..." rev="...">` shape as `SCAN`. |
| `TXN` | `SCHEMA` child; one or more `PUT`/`DEL` children | Multi-op transaction with one `dbschema` and a system-derived id. No author-chosen id. Standalone delete and cascade exposure are later. |

All five compile to the same typed `db` effect; core never performs DB I/O. `mx_rev` never lives in the body: `GET_DOCUMENT` returns it as scalar metadata, and `PUT_DOCUMENT` strips and rejects any `mx_*` attribute on the submitted document. A committed DB effect is not rolled back by a later `TRY/CATCH` (section 9.5). Full contract: DESIGN §19.

---

## 7. Expressions

Expressions are pure, shallow and non-suspending. The machine evaluates them recursively inside the handler; they never push frames.

| Tag | Children / attributes | Result |
|---|---|---|
| `NUM` | text | INT or FLOAT, by the form of the text (4.3); checked at load |
| `TEXT` | text | TEXT (raw text, entity-decoded by xmlform, not trimmed) |
| `CHAR` | `code` (integer literal) | TEXT: the one codepoint at that code; invalid code faults `type` |
| `GET` | `path`, optional `default` | TEXT |
| `EXISTS` | `path` | BOOL |
| `COUNT` | `path`, optional `default` | INT: number of ELEMENT children of the addressed container; a missing path returns the INT `default` |
| `ADD` `SUB` `MUL` | exactly 2 expressions | INT, or FLOAT if either operand is FLOAT |
| `DIV` `MOD` | exactly 2 expressions | INT only |
| `QUOT` | exactly 2 expressions | FLOAT |
| `TO_FLOAT` | exactly 1 expression | FLOAT |
| `FLOOR` `CEIL` `ROUND` `TRUNC` | exactly 1 expression | INT |
| `GT` `LT` `GE` `LE` | exactly 2 expressions | BOOL |
| `EQ` `NE` | exactly 2 expressions | BOOL |
| `AND` `OR` | exactly 2 BOOL expressions | BOOL, short-circuit left to right |
| `NOT` | exactly 1 BOOL expression | BOOL |
| `CONCAT` | zero or more expressions | TEXT (zero children gives the empty string) |
| `LEN` | exactly 1 expression | INT codepoint count |
| `SUBSTR` | exactly 3 expressions: text, 1-based start, length | TEXT |
| `CONTAINS` `STARTS_WITH` `ENDS_WITH` | exactly 2 expressions | BOOL |
| `UPPER` `LOWER` `TRIM` | exactly 1 expression | TEXT |
| `REPLACE` | exactly 3 expressions: text, old, new | TEXT |
| `INDEX_OF` | exactly 2 expressions: text, needle | INT 1-based codepoint index, or `0` |
| `JOIN` | `path`, `sep` | TEXT: direct child text of `path` joined by the static separator |

`CHAR` codes MUST be integer literals in `1..0x10FFFF`, excluding the surrogate
range `0xD800..0xDFFF` and the two noncharacters `0xFFFE` and `0xFFFF`; any
other code faults `type`. `SUBSTR` is 1-based, and a literal integer start of
`0` is a static validation error.

*Change from M0:* M0 requires "at least" the stated number of children and ignores extras. Under this spec the arity is exact and checked at load.

An operation used in the wrong position (an expression as a statement, a statement as an expression) is a load-time error.

---

## 8. Rules (xrules) and CALL

### 8.1 Definition and call

```xml
<xrules>
  <xrule name="is_big" params="n">
    <RETURN><GT><GET path="n"/><NUM>100</NUM></GT></RETURN>
  </xrule>
</xrules>
```

```xml
<CALL rule="is_big" into="big">
  <ARG name="n"><GET path="total"/></ARG>
</CALL>
```

A subtree is passed with `in=`, which clones it into the rule's `$in`:

```xml
<CALL rule="walk" in="tree" into="flat"/>
```

### 8.2 CALL is a statement

**Proposed.** `CALL` is a **statement**, not an expression. The result is written to the `into` path in the caller's scope document (omit `into` to discard it).

Why: it keeps expressions pure and non-suspending. A call needs a frame, and later a call may yield an effect. The cost is that a call cannot sit inside a condition: write `CALL ... into="t"` and then `IF` on `GET t`.

**Open:** allow `CALL` in expression position for rules proven pure and run to completion within the caller's fuel.

### 8.3 Binding and arguments

- A rule is resolved by name in the rule document(s) given to the machine (**Open:** where rule documents come from once services exist).
- `ARG` names MUST be exactly the rule's `params`, each once, in any order. An unknown rule or a wrong argument set is a **load-time** error.
- Scalar arguments are evaluated left to right in the caller's scope, then copied by value into the callee's local document as `<name>text</name>` elements.
- `CALL in="path"` clones the selected ELEMENT subtree into the callee's `$in`, charges cloned nodes once, and faults `limit` when the cloned bytes exceed `max_output_bytes`. A missing path faults `path`.
- `ARG tree` is removed and is a static error. `Value` remains scalar-only.

### 8.4 Frames

- `CALL` pushes a call frame with its own scratch document, `$in`, `$msg`, `$out`, and cursor.
- Call depth is limited (`max_call_depth`, default 64). Exceeding it raises `depth`.
- `RETURN` pops to the caller and grafts the callee's `$out` at `into` only if that `$out` was written. Falling off the end of a rule leaves the caller's target untouched.
- The callee never sees the caller's documents. Recursion is allowed, bounded by call depth and fuel.

### 8.5 Purity

L0 rules contain no effect operations, so a rule's result depends only on its arguments. A rule that performs an effect MUST declare it in `effects`, and the loader rejects undeclared use (DESIGN §19.0.2, §19.8). For v1 the enforced set is DB: `GET_DOCUMENT`/`SCAN` require `db-read`; `PUT_DOCUMENT`/`TXN` require `db-write`. A rule that calls another effectful rule MUST declare the callee's set transitively, computed to a fixpoint so recursion terminates. The declaration narrows, never widens, the actor/service capability mask. `SEND` and `INVOKE_STATIC` join this check after the DB corpus is migrated. A pure rule stays pure; a rule declaring effects is not assumed pure.

---

## 9. The machine

### 9.1 State

A machine is (program version, state document, frame stack, output buffer, counters).

### 9.2 Frames

| Frame | Holds |
|---|---|
| block | cursor: the node id of the **next statement** |
| while | owner node (for the condition) |
| for | owner node, counter, end, `var` |
| call | local document, `into` path, return cursor |
| try | owner node, body cursor |
| catch | owner node, handler cursor |
| finally | owner node, handler cursor |

**Decided.** Cursors are **node ids**, not positions, so advancing is O(1) and an insertion ahead of the cursor does not shift it. Edit remapping stores frame addresses by bind-time stable key (statement `id` or compact-subtree fingerprint) and falls back to an unchanged positional path (section 3.3).

### 9.3 Step

`step()` executes exactly one unit: the statement at the top cursor, or the end of a frame pass (pop the frame, or re-test a loop). It returns a **StepResult**:

- `RUNNING`: more to do.
- `DONE`: the stack is empty.
- `EFFECT`: the machine is parked on an effect (section 9.7).
- `SUSPENDED`: budget exhausted at a step boundary; run again with fresh fuel.
- `FAULTED`: a program fault was classified and stored in `machine.fault`.
- `ABORTED`: terminal halt outside an ordinary program fault (reserved for runtime abortion).

`StepResult` carries only the status kind; effects live on `machine.pending_effect` and faults on `machine.fault`. All transitions go through `Machine.move()` and an explicit successor table.

`run(fuel)` loops `step()` until `DONE`, `EFFECT`, `SUSPENDED`, `FAULTED`, or `ABORTED`.

### 9.4 Atomicity

**Decided (R5).** A handler evaluates everything first and writes last. `step()` advances the cursor *before* dispatching, but restores the saved frame, including its cursor, when the handler raises; a faulting statement is therefore not skipped on retry. Other step counters and the recorded `Fault` still change.

Exception: a `limit` fault raised by xmlform during the write itself (node limit, pool limit) is **fatal**. The machine becomes `FAULTED` and can only be discarded, edited explicitly, or restored from a snapshot.

This is what lets a supervisor retry or restore (DESIGN 11).

### 9.5 Faults

A fault carries `{code, message, node, step}`. Low-level helpers still raise detailed errors whose text starts with `code:`, but `step()` classifies program faults once, stores the result in `machine.fault`, and moves the machine to `FAULTED` (or `SUSPENDED` for `budget`). Host misuse still raises directly.

| Code | Raised when |
|---|---|
| `static` | load time only: the document failed validation (section 11) |
| `type` | a value cannot be coerced (not a number, a FLOAT where an INT is required, not a boolean), an `INVOKE_STATIC` payload is not one XML document, an invalid `CHAR` code, or invalid XML text at a store boundary |
| `arith` | INT overflow, division by zero, a FLOAT result that is NaN or infinite, a conversion outside INT range |
| `native` | a registered invokable failed, an invoke request has an invalid tool id, or a native operation has an I/O or invalid/non-text-byte error |
| `denied` | a registered invokable is outside the allowed capability mask, a filesystem path escapes its `NativeCtx` root, or a scheduler endpoint permission/capability/transport check fails |
| `path` | a path is undefined, or a `[n]` index is out of range |
| `rule` | rule-level misuse at run time |
| `depth` | call depth exceeded |
| `budget` | fuel exhausted |
| `limit` | an xmlform limit was hit (fatal, see 9.4), or `Fs.read` exceeded its byte limit |
| `state` | `step()` while an effect is pending, or on a `FAULTED`/`ABORTED` machine |
| `user` | `FAIL` with code `user` |

Catchable fault codes are `{type, arith, path, native, user}`.
`budget`, `limit`, `depth`, `state`, `static` and `denied` are never catchable.
`rule` is reserved for rule-level misuse and is not currently catchable. A
`FINALLY` clause still runs before an uncaught catchable fault propagates.

**Proposed (DB, DESIGN §19.7).** DB failures are `native` faults carrying a structured
subcode; they do not add a catchable code. Until the fault envelope carries
`err/subcode`, drivers put `subcode:detail` in `err/detail`. Subcodes:
`conflict` (EXPECT_REV mismatch or duplicate create), `missing`
(`missing="fault"`), `integrity` (FK/unique/CHECK violation; still caught as
`native`), `transient` (known not applied), and `indeterminate` (may have
applied; retry only with `EXPECT_REV`). `CATCH *` continues to cover all of
them because the code is still `native`. Row and byte page bounds are not a
`limit` fault: `SCAN` truncates a page at the byte cap; `limit` faults only for
a single document that exceeds the configured maximum or the graft cap.

### 9.6 Budget

**Decided.** Fuel is 1 per step plus 1 per expression node evaluated. `run(fuel)` stops with `SUSPENDED` and `machine.fault.code == "budget"` when fuel runs out. The machine is left on a step boundary and can be run again with fresh fuel. The actor scheduler treats that status as preemption, not failure (DESIGN 8.4 and 11). M0's `steps` counter stays as a statistic.

### 9.7 Effects boundary

**Decided.** L0 defines the effect contract. The shipped yielding statements are `SEND`, which yields `<message>`, and `INVOKE_STATIC`, which yields `<invoke>`; `RECEIVE` remains Proposed in section 6.

1. A handler that needs the outside world returns `YIELD(request document, into path)`.
2. The machine completes the step (the cursor advances) and parks with the request in `machine.pending_effect`; the effect carries its scope id and program generation.
3. The scheduler performs the effect and calls `Machine.resume(EffectResult)` with the result. A stale scope or generation faults `state`.
4. `resume` writes a scalar result's canonical text at `into`, or grafts a tree result there (below), then moves the machine back to `RUNNING`. An empty `into` discards the result. `resume_fault` is the separate failure path.

**Proposed (DB, DESIGN §19.5).** A third effect request, `<db>`, carries a typed request (`op`, `schema`, `doc`, `key`, and operands). `GET_DOCUMENT`, `PUT_DOCUMENT`, `SCAN`, and `TXN` compile to it. Executors use `submit`/`poll` even when inline, so a synchronous handler is not part of the contract. A read and a write are both parked and, when the executor journals, journaled with the delivery identity so revival can replay the result. A bare direct run has no journal or replay and writes no `mx_txn` (section 19.0.3). A DB effect is one transaction; core never opens, holds, or rolls back a transaction, and a later workflow fault never undoes a committed write.

**Decided (Phase 9U clean break).** `SEND into` is removed. The scheduler sends the `<message>` and resumes the sender with an empty scalar result; actor-to-actor ask replies are delivered as new messages with `reply-to`, `corr`, and `in-reply-to`. Explicit `REPLY` is removed. Declared in-process endpoint targets are shipped; same-host and remote transport adapters remain open in `docs/IMPLEMENTATION_ROADMAP.md`.

**Decided (Phase 3; clean-break 9U.3).** `INVOKE_STATIC` is always parked as an effect. Its `$in` XML is parsed or cloned before the effect is yielded; input parse failure is a machine `type` fault. A registered tool receives that `$in` document, writes a fresh `$out` document, and the driver converts `$out` to an `EffectResult` for `Machine.resume()`. Tool failure is a scheduler/actor `native` fault and does not write `into`. Most shipped natives write scalar text to `$out`; the invoker may clone and parse their canonical text, while `Json.parse` writes a tree (section 5.6).

**Decided (Phase 4).** The CLI runner resolves effects locally: `<message>` effects
resume with a fixture, and `<invoke>` effects dispatch through the native
invokable pack. Tool failure calls `Machine.resume_fault(code, message)`, so a
`native` or `denied` failure can be caught by `TRY/CATCH`. The native pack at
that phase was `Xml.parse`, `Xml.serialize`, `Fs.read`, `Fs.write`, `Fs.exists`,
`Env.get`, `Rand.int` and `Echo`; Phase 7 added `Json.parse` and
`Json.stringify` (`mxcore/core/natives.mojo`).

**Decided (Phase 6; clean-break 9U.3).** `EffectResult` (`mxcore/core/effect_result.mojo`)
is the host result model: `EffectResult.from_value(Value)` carries a scalar and
`EffectResult.from_tree(XMLform)` carries a tree. Invokables now implement
`invoke($in, $out, NativeCtx)`; `InvokableTable`, the scheduler, the CLI resolver,
the golden runner and custom test tools use the unified `$in`/`$out` boundary.
Drivers call `effect_result_from_out($out)` before `Machine.resume()`, so golden
behavior is unchanged. The scheduler holds one `effect_result` for `<message>`
fixtures, set with `set_effect_result(EffectResult)` and delivered with
`resume_actor(name, EffectResult)`; `resume_actor_xml` is gone.

**Decided (tree graft).** A tree result is cloned for isolation and grafted at
`into`: the target tag is kept, target attributes are cleared, and the result
root's attributes, direct text and ELEMENT children are copied. The final
committed target subtree's canonical byte length is checked against
`MachineLimits.max_output_bytes` before live mutation.
The graft runs on a cloned data candidate, so a limit or path failure leaves
`machine.data` and `machine.pending_effect` unchanged; on success the candidate's
root contents replace the live data root in place, so handles taken before the
resume stay valid.

**Decided (Phase 7).** `Json.parse` and `Json.stringify` are native ids 8 and 9
in the packed invokable table, both `CAP_PURE`, available in the `mxrun` native
pack and scheduler tests (section 11.4). `Json.parse` receives `$in` carrying `<text>raw JSON</text>` and writes a tree
to `$out` in the typed encoding of section 5.6. `Json.stringify` receives an
`$in` root carrying `jt` and writes compact JSON text to `$out`. Parser faults are `native` for
duplicate keys, illegal controls, lone surrogates and invalid literals or
numbers, and `limit` for depth, node or source-size limits. The stringifier
rejects unknown `jt`, unexpected attributes, non-whitespace direct text on
containers, invalid number lexemes, a bool other than `true`/`false`, a non-empty
null and string child elements with `native`. Invoke payload parsing uses the
data whitespace policy consistently in core, actors and the CLI, so typed XML
with whitespace-bearing text survives the round trip.

**Decided (native context).** Every invokable receives a `NativeCtx`. The `Fs`
natives accept relative paths only: empty paths, absolute paths and any `..`
component are rejected. Existing paths and writable parents are resolved with
symlinks followed, then confined to the context's canonical root; an escape is
`denied`. I/O errors and bytes that are not valid XML text (section 4.6) are
`native`. `Fs.read` over `NativeCtx`'s byte limit is `limit`; the default limit
is 16 MiB. `mxrun` accepts `--root DIR`, the task runner uses a per-task root,
and `Scheduler` starts with native root `.` and exposes `set_native_ctx()`.

Calling `step()` on a machine with a pending effect raises `state`. The interpreter never performs an effect itself.

### 9.8 Determinism

**Proposed.** L0 operations read no clock, no randomness, no ids, no network and no files. Given the same (program version, state document, effect results), a machine makes the same transitions. This is what makes journal replay possible (DESIGN 10).

### 9.9 `TRY/CATCH/FINALLY` (shipped)

`TRY` pushes a frame that owns its `BODY`. A catchable fault in that frame, or
in any nested frame, unwinds to the innermost matching handler:

- `CATCH code="c"` matches only that code. `CATCH code="*"` is a catch-all
  and matches only the catchable set `{type, arith, path, native, user}`; it
  never catches `budget`, `limit`, `depth`, `state`, `static`, or `denied`.
  The first matching clause wins.
- Before the handler runs, `err/code`, `err/message`, `err/detail`,
  `err/line`, `err/col`, and `err/tag` are written as TEXT in the current data
  document. `err/code` is the classified code; `err/message` is the full
  `code: message` text with location suffix when available; `err/detail` is
  the raw fault body without that location suffix; `err/line` and `err/col`
  are the source position when available; `err/tag` is the faulting element
  tag when available.
- A handler that raises a catchable fault can be caught by an outer `TRY`.
- `FINALLY` runs after a normal `BODY`, after a `CATCH`, and before an uncaught
  catchable fault propagates. It does not run for `budget`, `limit` or `state`.
- Uncatchable faults go straight to `FAULTED` (or `SUSPENDED` for `budget`)
  without invoking a handler.

Section 9.4 atomicity still applies: the faulting statement itself does not
commit its writes, but writes made by earlier statements remain. `FAIL code`
must be a literal TEXT from the catchable set; an uncatchable code is a static
error.

---

## 10. Versions and hot edit

**Proposed** (this changes what the M0 tests do; see section 15).

1. A validated program document is **immutable**: a *version*.
2. Editing means clone, patch, validate, publish a new version. Never in place.
3. Instances **pin** the version they started on. New instances and new messages use the latest. Migration happens only through an explicit `MIGRATE` block (reserved).
4. **Dev mode.** `machine.edit(patch)` applies the patch to a clone, validates it, and swaps the new program version in at the next step boundary. Active frames are re-resolved by statement `id`, otherwise by compact-subtree fingerprint, then by unchanged positional address. If any active frame cannot be re-resolved, the edit is **rejected**, never half-applied; already committed data writes are not rolled back.
5. An invalid document is never visible to a running machine.

---

## 11. Static validation (the registry and grammar layer)

**Decided (R4).** `validate(program, rules)` runs once per version and raises a static error on the first rejection. Nothing executes unvalidated. The validator, capability whitelist, binder and runtime dispatcher all come from one `Registry` of `OpSpec` rows; there is no separate closed `SchemaRow` table.

### 11.1 Checks

- Closed tag set per position: unknown tags, wrong parent class, wrong child order and shape.
- Exact arity of every operation and clause, with `needs at least N` / `needs at most N` errors.
- Required and unknown attributes.
- Path grammar for every `path`, `var`, `from`, `in` and `into` attribute, including root selectors and read-only `$in`/`$msg`.
- `NUM` text parses as an integer or float. `CHAR code` and any `COUNT default`
  parse as integer literals. A literal integer start of `0` in `SUBSTR` is
  rejected, and `COPY as` MUST be a valid xmlform name.
- Statement `id` uniqueness.
- `BREAK` / `CONTINUE` / `RETURN` containment (section 6).
- `CALL` target exists, and its `ARG` set matches `params`.
- `next` target exists when the program declares graph nodes.
- `SEND` has `to` and `type`; `corr` is literal text. `SEND id` is accepted but ignored; the scheduler mints message ids. `into`, `REPLY`, and `ARG tree` are unknown attributes/tags and are rejected.
- `INVOKE_STATIC` has `name` and a valid `into`; `name` resolves through the compile-time invokable registry, and the tool's capability mask must fit the registry's allowed mask. Unknown or non-allowed names are `static` errors. `from` and the expression child are mutually exclusive and exactly one is required; `from` is a valid path when present.
- Operations used in the right position (statement versus expression).
- Capitalised tags inside `LITERAL` are inert, not checked (reserved).
- xmlform's depth and node limits.

### 11.2 Errors

Errors have the form `line:col: static: message`, using xmlform's `position()`. Where the tag is valid in another spelling or another position, the message says so (`<If>: did you mean <IF>?`).

### 11.3 Binding

After validation, the binder builds a table from interned tag id to dense op id (xmlform `tagId` / `lookupName`), so dispatch is an Int index with no `String` allocated per step. Interned ids are per arena, so the table is per document and rebuilt per version.

### 11.4 The op registry

**Decided (R4).** One `Registry`, one `OpSpec` row per tag: canonical spelling, position, allowed attributes, child grammar, check id, thin handler and optional `before` / `after` hooks. A tag with no row never validates and never runs. This is also where UPPERCASE versus PascalCase (section 2.1) is decided, in one place.

A grammar is a space-separated token list: `E` for an expression, `S` for a statement, literal clause names such as `THEN`, `?` for optional and `*` for repeat. Clause order is part of the grammar; a second `THEN` or an out-of-order clause is rejected even when every individual tag is known.

The built-in registry is installable as a value. A host may register additional tags before constructing a `Program` or `Machine`; after construction the registry is frozen and shared by `ArcPointer`, so registration is a compile/load-time capability decision, not a runtime mutation.

The same registry value carries an `InvokableTable` generated from a compile-time type pack. `bind(name)` is compile-time-unrolled and returns a dense integer id; `invoke(id, $in, $out, ctx)` dispatches by integer only and mutates `$out`. There is no runtime `Dict[String, function]`, reflection, or method-name lookup. Capability classes are `pure`, `read`, `write`, `exec` and `net`; the registry mask is the whitelist and can be narrowed per service.

### 11.5 What stays at run time

Only data-dependent conditions: `type`, `arith`, `path`, `depth`, `budget`, `limit`. Invoke-boundary failures are classified as `native` or `denied`; they are not validation decisions.

---

## 12. Limits

| Limit | Default | Fault |
|---|---|---|
| `max_call_depth` | 64 | `depth` |
| fuel per `run` | caller-supplied (M0 used 100000 steps) | `budget` |
| `max_output_bytes` | 1 MiB (final committed target subtree canonical bytes, including tree grafts and cloned `CALL in` documents) | `limit` |
| program document | xmlform `Limits` (depth 256, 1M nodes) | `static` |
| scope document | xmlform `Limits`; see 14 (node count is cumulative) | `limit` |
| `Fs.read` result | 16 MiB (overridable per `NativeCtx`) | `limit` |
| JSON parse/stringify | `data_limits()` depth/node/source size | `limit` |
| `max_scan_limit` | 1000 | `limit` (static; larger `LIMIT` is a load error) |
| `max_scan_bytes` | TBD (DESIGN §19.15) | a page truncates with `more=true`; `limit` only for one oversized document |
| maximum document size | TBD, at or below `max_scan_bytes` (DESIGN §19.15) | `limit` on write |
| `max_pending_db_effects` | TBD (DESIGN §19.15) | `native`/`transient` (`db busy`) |

---

## 13. Reserved names

L0 does not define these; they are reserved so later layers do not collide with L0.

- **Declarations (lowercase):** `workflows`, `service`, `actor`, `supervisor`, `message`, `payload`, `node`, `start`, `end`, `next`, `decision`, `wait`, `fork`, `join`, `sub_workflow`, `patch`.
- **Operations (capitalised, still reserved):** `SPAWN`, `STOP`, `INVOKE_INSTANCE`, `MIGRATE`, `MONITOR`, `LITERAL`, `QUERY`, `LOG`, and the math set `SQRT`, `POW`, `EXP`, `LOG10`, `SIN`, `COS`, `ABS`, `MIN`, `MAX`.
- `SEND` and `INVOKE_STATIC` are defined in section 6. `RECEIVE` is Proposed in section 6 rather than merely reserved.

---

## 14. Implementation requirements this spec surfaces

These are not language semantics. They are what the implementation needs for the semantics above to hold in a long-running machine.

| # | Requirement | Reason |
|---|---|---|
| R1 | `setText` reuses an existing single text node instead of allocating a new one | Every `SET` currently creates a node; the arena's cumulative node limit (1M by default) is hit after about a million `SET`s |
| R2 | `find_path` allocates its `seen` list only for `//` and `..` steps | It is sized to every node ever created and allocated per step, so lookups get slower as garbage accumulates |
| R3 | State documents are compacted (`clone()` and swap) at tick or snapshot boundaries | Removed nodes are never reclaimed |
| R4 | Node-id cursors via `next_sibling` | `child(i)` and `len()` rebuild a list on each call, so a block of n statements costs O(n^2) |
| R5 | Dispatch on interned tag ids | No per-step `String` allocation |
| R6 | `_find_name` gets a hash index if profiling shows the linear scan matters | Attribute lookup goes through it |
| R7 | `Float64` to text produces the shortest round-trip form in the layout of 4.5 (check Mojo's `String(Float64)`; if it differs, implement the conversion) | Journals, snapshots and TEXT comparison depend on exactly one spelling per value |
| R8 | Exact INT versus FLOAT comparison | A lossy INT to FLOAT conversion would make large integers compare equal |

---

## 15. Migration from M0 (`wfcore`)

Behaviour changes, in order of impact:

1. **Tag rename** to capitalised spellings. Registered tags and test fixtures change; nothing structural.
2. **Validation up front.** `unknown statement tag`, `set without path` and similar become load-time `static` errors. The M0 test "if without `<then>` raises when cond true" becomes a load-time error whether or not the condition is true.
3. **`EQ` / `NE`** no longer compare two TEXT values numerically (4.3).
4. **Checked arithmetic** (4.4).
5. **Exact arity** (section 7).
6. **Fault codes** prefix error text (9.5). Tests match on the code.
7. **Atomic steps** (9.4).
8. **Hot edit** goes through `edit()` and versions (section 10). The M0 tests that call `setText` on the live program become tests of `edit()`.
9. **New statements:** `BREAK`, `CONTINUE`, `RETURN`, `CALL`. **New expression:** `EXISTS`.
10. **Packaging.** `wfcore` moves into the package as `mxlang`, and its import changes from `from wfcore import ...` to `from mxlang import ...`.
11. **Floats.** `NUM` accepts float literals, and arithmetic on stored text such as `"2.5"` no longer raises `type`. `DIV` and `MOD` stay INT-only. New expressions: `QUOT`, `TO_FLOAT`, `FLOOR`, `CEIL`, `ROUND`, `TRUNC`.

Unchanged from M0: `SEQ`, `SET`, `PRINT`, `IF`, `WHILE`, `FOR` (including the empty-range and last-value behaviour), `HALT`, short-circuit `AND` / `OR`, `GET default`.

---

## 16. Test obligations

Each item below is a test group to write before or with the implementation.

- **Classes and casing:** a lowercase tag in code position is rejected; a case variant gets the hint; `LITERAL` content is inert.
- **Values:** the `EQ` / `NE` matrix (TEXT/TEXT, TEXT/INT, BOOL/BOOL, `"007"` versus `"7"`); overflow on `ADD`, `SUB`, `MUL`; the `DIV` / `MOD` table in 4.4; boolean strictness; `CHAR` one-codepoint results and invalid codes.
- **XML text validity:** parse and mutation boundaries reject raw C0 controls except tab/LF/CR, surrogate encodings and U+FFFE/U+FFFF; whitespace-only text is valid and preserved in data documents.
- **Floats:**
  - literals accepted (`1.`, `.5`, `1e3`, `-2.5E-3`) and rejected (`1_0`, `nan`, `inf`, `0x1p3`, `1,5`, `e3`, `1e`);
  - text to FLOAT to text round-trip over many random bit patterns, and the canonical-form cases (`0.1`, `1e+16`, `1.5e-07`, `-0.0`);
  - mixed INT/FLOAT arithmetic, and the exact comparison (`9007199254740993` versus `9007199254740992.0`);
  - `QUOT` by zero, overflow to infinity and `0.0` by `0.0` raise `arith`;
  - `FLOOR` / `CEIL` / `ROUND` / `TRUNC`, including ties to even and out-of-range results;
  - `DIV` / `MOD` / `FOR` with a FLOAT raise `type`.
- **Paths:** the grammar rejects `.`, `..`, `*`, `//`, predicates; `name[n]` append and out-of-range; `GET default`; `COUNT default` as INT; zero-child `COUNT`; `EXISTS`.
- **Statements:** `BREAK` / `CONTINUE` inside nested `IF` inside `FOR` and `WHILE`; `HALT` inside a call; `FOR` bound capture versus `WHILE` re-read; `COPY as` rename.
- **Rules:** wrong `ARG` set is a load error; call depth fault; the callee cannot see the caller's document; `CALL in` clones a subtree into the callee's `$in`; `RETURN` writes the callee's `$out` and only grafts at `into` when written.
- **Machine:** a faulting step leaves state unchanged and can be retried after an edit; step-by-step equals `run`; an effect stub yields and `resume(EffectResult)` writes `into`; `step()` while pending raises `state`.
- **Validation:** a program with a latent error after side-effecting statements does not run at all; noninteger `CHAR code` and `COUNT default`, literal `SUBSTR` start `0` and invalid `COPY as` are static errors.
- **Effects:** `SEND` yields a `<message>` and resumes with an empty result; `SEND corr` is literal text; `SEND into` and `REPLY` are rejected; `INVOKE_STATIC` yields an integer-bound `<invoke>`, parses exactly one XML document or clones a `from` subtree into `$in`, rejects unknown and non-whitelisted names statically, treats malformed input text as `type`, invokes a tool that writes `$out`, commits its result to `into` (canonical text for a scalar, an atomic tree graft for a tree), keeps input/output trees isolated from caller data, checks the final committed target subtree against `max_output_bytes` before live mutation, and leaves data and the pending effect unchanged on an oversized or failed graft.
- **JSON:** `Json.parse` produces the typed encoding of 5.6 and `Json.stringify` reproduces compact, document-ordered, byte-stable text; differential tests against Python `json` cover valid round-trips and accept/reject agreement, including duplicate keys, illegal controls, lone surrogates and invalid literals or numbers. The golden `json_roundtrip` case and the `messages_json` task pin the `from` payload path.
- **Native context:** `Fs` natives require relative paths, reject absolute paths and `..`, resolve symlinks before confinement, map escapes to `denied`, map I/O and invalid/non-text bytes to `native`, and map oversized reads to `limit`; `mxrun --root` and per-task roots confine effects.
- **Response envelope:** success and fault both produce a standalone parseable XMLform `<RESPONSE>` with `status` and `corr`; failure carries `<error>`, success carries `<payload><result>...</result></payload>`, and the returned document is not an alias of responder data.
- **Determinism:** two runs of the same inputs produce identical state and output.
- **Property:** random valid programs give the same result stepped and run.

---

## 17. Open questions (consolidated)

1. UPPERCASE versus PascalCase canonical spelling (2.1).
2. Floats: a math library and its determinism policy; whether NaN and infinity may ever be representable; a decimal (fixed-point) kind for money, since binary floats cannot hold most decimal fractions; the `ROUND` mode (ties to even is the proposal) (4.5).
3. Computed (indirect) paths (5.2).
4. Structured values for `ARG`, `RETURN`, `SET` (5.5).
5. `CALL` in expression position for pure rules (8.2).
6. Where rule documents come from once services exist (8.3).
7. Ordering comparison on TEXT, and a `BY` step or descending range for `FOR`.
8. `PRINT` versus a `LOG` effect (section 6).
9. Whether statement `id`s become mandatory for services (3.3).
10. `TRY/EXCEPT` as narrow L1: catchable codes, no `budget`/`limit`, undo log versus restricted blocks.
11. Whether workflows can structurally inspect an `INVOKE_STATIC` result, or only pass the XMLform document through opaquely. Shipped answer: scalar results are opaque canonical text, while a tree result can be grafted at `into` and read with paths; `Json.parse` is now a shipped tree-building native (section 5.6), and other shipped natives still return scalars.
12. `RECEIVE` pattern language after the initial correlated-token form (section 6).

DB semantics are no longer open in this list. The target contract and the remaining implementation inputs live in DESIGN §19 and §19.15; DB statements and rule effects are Proposed until that section ships.

---

## Appendix A. Examples

### A.1 Sum of the even numbers 1..10

The M0 demo, in the capitalised vocabulary.

```xml
<workflow name="demo" version="1">
  <SET path="sum"><NUM>0</NUM></SET>
  <FOR var="i">
    <FROM><NUM>1</NUM></FROM>
    <TO><NUM>10</NUM></TO>
    <BODY>
      <IF>
        <EQ><MOD><GET path="i"/><NUM>2</NUM></MOD><NUM>0</NUM></EQ>
        <THEN>
          <SET path="sum"><ADD><GET path="sum"/><GET path="i"/></ADD></SET>
        </THEN>
      </IF>
    </BODY>
  </FOR>
  <PRINT>
    <CONCAT><TEXT>sum of evens 1..10 = </TEXT><GET path="sum"/></CONCAT>
  </PRINT>
</workflow>
```

Result: `sum` is `30`.

### A.2 BREAK

Find the first multiple of 7 above 21.

```xml
<workflow>
  <FOR var="i">
    <FROM><NUM>22</NUM></FROM>
    <TO><NUM>100</NUM></TO>
    <BODY>
      <IF>
        <EQ><MOD><GET path="i"/><NUM>7</NUM></MOD><NUM>0</NUM></EQ>
        <THEN>
          <SET path="found"><GET path="i"/></SET>
          <BREAK/>
        </THEN>
      </IF>
    </BODY>
  </FOR>
</workflow>
```

Result: `found` is `28`. `BREAK` unwinds the `THEN` block frame and the `FOR` frame.

### A.3 A rule and a call

```xml
<xrules>
  <xrule name="is_big" params="n">
    <RETURN><GT><GET path="n"/><NUM>100</NUM></GT></RETURN>
  </xrule>
</xrules>
```

```xml
<workflow>
  <SET path="total"><NUM>120</NUM></SET>
  <CALL rule="is_big" into="big">
    <ARG name="n"><GET path="total"/></ARG>
  </CALL>
  <IF>
    <GET path="big"/>
    <THEN><SET path="status"><TEXT>approval</TEXT></SET></THEN>
    <ELSE><SET path="status"><TEXT>approve</TEXT></SET></ELSE>
  </IF>
</workflow>
```

Result: `big` is `true`, `status` is `approval`. The condition `<GET path="big"/>` is TEXT `true`, coerced to BOOL by the rule in 4.3.

### A.4 Floats

```xml
<workflow>
  <SET path="avg"><QUOT><NUM>5</NUM><NUM>2</NUM></QUOT></SET>
  <SET path="whole"><ROUND><GET path="avg"/></ROUND></SET>
  <SET path="sum"><ADD><NUM>0.1</NUM><NUM>0.2</NUM></ADD></SET>
  <SET path="same"><EQ><GET path="sum"/><NUM>0.3</NUM></EQ></SET>
</workflow>
```

Result: `avg` is `2.5`; `whole` is `2` (ties to even); `sum` is `0.30000000000000004`; `same` is `false`. Binary floats do not hold `0.1` exactly, which is why a decimal kind is an open question (section 17).

### A.5 What static validation rejects

```xml
<workflow>
  <SET path="x"><NUM>1</NUM></SET>
  <If><GET path="x"/><Then><HALT/></Then></If>
</workflow>
```

Rejected at load, before `SET` runs: `3:3: static: unknown tag <If>; did you mean <IF>?`

### Core vs host service wiring

- **Core interpreter, not service.** `mxlang` / `mx-lang` Workflow+XRules+`Effect`, no `mxcore.actors`, no `service`, no `mxcore.Host`, no `DocStore`, no `mxdb-pg`, no Postgres, no `mx-http`. `<message>`,`<invoke>`,`<db>`. `mxcore` service assembly `mxhost`,`mxrun`.
- **Fixed `<message>` attrs + one `<payload>`.** `<SEND>` maps to `<message>`, `SEND id` accepted ignored, `SEND into` removed, no `REPLY`. `SEND` not `INVOKE_STATIC`. `INVOKE_STATIC` separate `<invoke>`. `mxcore.actors`.
- **No sockets/HTTP in core.** host `mx-http`, `mxcore.Host`, `mxhost`, `mxrun`, `mxdb-pg`. Remote `mx-http` `mxhost`. `mxdb-pg` `mx-lang`.
- **`<db>` core vocabulary, backend not.** `mxlang.db_ops`, `CAP_DB_*`, `mxcore.db_dispatch`, `DocStore`, `mxdb-pg`, `mxdb-mongo`, `mxpersist`. `mxwork`.
