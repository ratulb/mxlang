# How mxlang Works: Interpreting the Interpreter


This tutorial starts with what an interpreter is, builds a tiny one, finds its limit, and then shows how mxlang gets past that limit. Each section builds on the one before.

## 1. What an interpreter does

A program is only text. Something has to read it and make things happen. A **compiler** translates the whole program into another form, to be run later. An **interpreter** walks through the program and does what it says, as it goes.

Most interpreters do two jobs:

1. **Read.** Turn the text into a tree, so that the structure is explicit.
2. **Walk.** Visit the tree node by node, and act on each node.

Take `total + i`. As a tree, it is an "add" node with two children:

```text
      ADD
     /   \
GET total  GET i
```

To get the answer, you first get the answer of each child, then add them. That is nearly the whole idea.

There are two kinds of node, and keeping them apart makes everything else easier:

- An **expression** produces a value. `ADD`, `GET` and `NUM` are expressions.
- A **statement** changes something or decides what runs next. `SET` and `WHILE` are statements.

In mxlang, programs are written as XML, so the text is already a tree. `total = total + i` looks like this:

```xml
<SET path="total">
  <ADD><GET path="total"/><GET path="i"/></ADD>
</SET>
```

## 2. A tiny interpreter

Here is a complete interpreter for a five-tag language, in Python:

```python
import xml.etree.ElementTree as ET

def evaluate(n, env):                 # expressions produce values
    if n.tag == "NUM": return int(n.text)
    if n.tag == "GET": return env[n.get("path")]
    if n.tag == "ADD": return evaluate(n[0], env) + evaluate(n[1], env)
    if n.tag == "LE":  return evaluate(n[0], env) <= evaluate(n[1], env)
    raise ValueError("not an expression: " + n.tag)

def execute(n, env):                  # statements change things
    if n.tag == "SET":
        env[n.get("path")] = evaluate(n[0], env)
    elif n.tag == "WHILE":
        while evaluate(n[0], env):
            execute(n[1], env)
    elif n.tag in ("PROGRAM", "BODY"):
        for child in n:
            execute(child, env)
    else:
        raise ValueError("unknown tag: " + n.tag)
```

Feed it a loop that adds 1 and 2, and it ends with `{'i': 3, 'total': 3}`.

This style is called a **tree-walking interpreter**. It is short and clear: `execute` calls itself for every nested statement.

## 3. The catch: you cannot pause it

Now suppose one tag must call a slow service, and the answer arrives an hour later. Or the process may be restarted halfway through.

Where is the program at that moment? The answer is buried in Python's own call stack: a `for` loop inside `execute`, inside a `while` loop, inside another `execute`. You cannot save that to a file or send it to another machine.

The cure is to stop using the language's call stack and **keep your own**. Each entry records a node and how far you have got inside it. This version runs the same language:

```python
def run(stack, env, budget):
    while stack and budget:
        budget -= 1
        node, cursor = stack.pop()
        if node.tag == "SET":
            env[node.get("path")] = evaluate(node[0], env)
        elif node.tag == "WHILE":
            if evaluate(node[0], env):
                stack += [(node, 0), (node[1], 0)]
        elif cursor < len(node):
            stack += [(node, cursor + 1), (node[cursor], 0)]
    return stack
```

Stop it after five steps and the whole position is visible:

```text
variables: {'i': 1, 'total': 0}
stack:     [('PROGRAM', 3), ('WHILE', 0)]
```

That is plain data. Save the variables and the stack, load them later, call `run` again, and the program finishes with the right answer.

**This is the central idea of mxlang.** Everything that follows is this idea, made strict and complete.

## 4. From the toy to mxlang

mxlang is a library written in Mojo. A **host** (your application) gives it a program and a data document. A **machine** runs the program. When the program needs the outside world, the machine stops and asks the host.

```text
XML sources --load--> Program (fixed once built)
                         |
data document ------> Machine ----> done: result
                         |    ----> faulted: a typed error
                         |    ----> suspended: out of fuel
                         |    ----> effect: waiting for the host
                         ^                       |
                         +------ answer ---------+
```

| In the toy | In mxlang | Why it differs |
| --- | --- | --- |
| `if n.tag == ...` chain | A table of tag implementations | New tags need no change to the core |
| `(node, cursor)` pairs | `Activation` records | Fixed size, so easy to save |
| Loop in `run` | The **kernel** | Knows nothing about particular tags |
| Python exceptions | Typed **faults** | Programs can catch them |
| `budget` | **Fuel** | A runaway loop cannot hang the host |
| No way out | **Effects** | All I/O goes through the host |

## 5. Anatomy of a program

This is the program we will trace. It adds 1 and 2:

```xml
<workflow name="tally" version="1">
  <SET path="i"><NUM>1</NUM></SET>
  <SET path="total"><NUM>0</NUM></SET>
  <WHILE>
    <LE><GET path="i"/><NUM>2</NUM></LE>
    <BODY>
      <SET path="total"><ADD><GET path="total"/><GET path="i"/></ADD></SET>
      <SET path="i"><ADD><GET path="i"/><NUM>1</NUM></ADD></SET>
    </BODY>
  </WHILE>
  <RETURN><GET path="total"/></RETURN>
</workflow>
```

The spelling of a tag tells you its role. **UPPERCASE** tags are code. Lowercase `workflow`, `task` and `xrule` are declarations that give the program its structure; `next` is the one lowercase tag that is code (a jump to a named task). Anything else is data.

A running program sees four documents:

| Path starts with | Meaning | Who can write it |
| --- | --- | --- |
| a bare name, such as `total` | Working data | The program |
| `$out` | The result | The program |
| `$in` | Input for this run | Only the host |
| `$msg` | Message headers | Only the host |

## 6. Loading: before anything runs

Loading happens once, in five steps.

1. **Parse.** Each source becomes an `XMLform` tree, and each node has an id.
2. **Bind and validate.** Each node is matched to a tag implementation, and each tag checks its own shape. `SET` checks that it has a `path`. `BREAK` checks that it is inside a loop.
3. **Collect names**, such as reusable rules (`xrule`).
4. **Link check.** For example, two global rules may not share a name.
5. **Pick the entry point**, by default the root of the first source.

Binding is worth a closer look. A **registry** holds every known tag. Calling `freeze()` seals it and gives each tag a number. Loading then records, for every node id, the number of its tag. While running, the machine jumps straight to the right function without comparing tag names.

The benefit of checking early is that mistakes surface before any work is done. A misspelt `<SETT>` ends in the fault `static: unknown tag <SETT>`.

## 7. The machine's three moving parts

### The activation stack

An **activation** is one entry on the stack: a tag that has started and not yet finished. It holds the tag number, the node id, a **cursor** (which child comes next), three spare integers (`s0` to `s2`) and a scope handle. It holds no text and no values, so it is trivial to save. The spare integers mean whatever the tag wants: `workflow` keeps its scope handle in `s0`, `FOR` keeps its loop variable there, and `INVOKE_STATIC` uses `s0=1` as its "waiting" flag (section 11).

### Directives

A tag never touches the stack. It does its bit of work and returns a **directive**, which tells the kernel what to do next.

| Directive | Meaning |
| --- | --- |
| `DONE` | I am finished |
| `PUSH(child)` | Run this child, then come back to me |
| `STAY` | Keep my place and call me again |
| `YIELD` | I need the outside world; park the machine |
| `HALT` | Stop the program |
| `RAISE` | Leave early: a return, break, continue, next or fault |
| `PASS` | I do not handle this early exit; ask my parent |

### The operations a tag can implement

| Operation | When the kernel calls it |
| --- | --- |
| `validate` | At load time |
| `eval` | When the tag is used as an expression |
| `exec` | When the tag is reached as a statement |
| `enter` | When its activation begins |
| `resume` | When a child or an effect has finished |
| `unwind` | When an early exit passes through |

Most tags need only one or two. The rest do the sensible nothing.

The kernel is then a small loop: take the current directive, apply it, get the next directive. Each turn of the loop is one **tick** and costs one unit of fuel. One subtlety: the step that discovers the budget is exhausted is counted too, so a machine recorded stop-and-go (section 13) shows roughly twice as many steps as ticks; uninterrupted, ticks and steps agree.

## 8. Expressions: the easy part

Expressions never go on the activation stack. A statement calls `eval`, and `eval` calls `eval` on the children, just like the toy. For `total = total + i` on the second pass, where `total` is 1 and `i` is 2:

```text
SET total
  eval ADD
    eval GET total  -> 1
    eval GET i      -> 2
  ADD               -> 3
write 3 to total
answer DONE
```

This is safe because an expression cannot pause and cannot change anything. Only statements can, so only statements need a saved position. The honest caveat: `eval` recursion runs on the host's own call stack for the duration of that one tick, so a deeply nested expression is bounded by the host stack rather than by fuel. It still cannot pause, so nothing there needs saving.

## 9. Trace one: a loop, tick by tick

Here is the program from section 5 running on an empty document. `c` is the cursor. The stack is written from bottom to top.

| Tick | What happens | Stack afterwards | Data afterwards |
| --- | --- | --- | --- |
| start | `workflow` begins and asks for child 1 | workflow(c=1) | empty |
| 1 | `SET i` runs; workflow asks for child 2 | workflow(c=2) | i=1 |
| 2 | `SET total` runs; workflow asks for `WHILE` | workflow(c=3) | i=1, total=0 |
| 3 | `WHILE` begins; 1 <= 2 is true; asks for `BODY` | workflow, WHILE | no change |
| 4 | `BODY` begins; asks for its first `SET` | workflow, WHILE, BODY(c=1) | no change |
| 5 | `SET total` runs; `BODY` asks for the next child | workflow, WHILE, BODY(c=2) | total=1 |
| 6 | `SET i` runs; `BODY` has no more, says `DONE` | workflow, WHILE, BODY | i=2 |
| 7 | `BODY` popped; `WHILE` resumes; 2 <= 2 is true | workflow, WHILE | no change |
| 8 | `BODY` begins again | workflow, WHILE, BODY(c=1) | no change |
| 9 | `SET total` runs | workflow, WHILE, BODY(c=2) | total=3 |
| 10 | `SET i` runs; `BODY` says `DONE` | workflow, WHILE, BODY | i=3 |
| 11 | `WHILE` resumes; 3 <= 2 is false; `DONE` | workflow, WHILE | no change |
| 12 | `WHILE` popped; workflow asks for `RETURN` | workflow(c=4) | no change |
| 13 | `RETURN` stores 3 as the result; answers `RAISE` | workflow | no change |
| 14 | The return unwinds past `workflow`; finished | empty | result is 3 |

Three things are worth noticing.

- **A `SET` never appears on the stack.** It finishes at once, so the kernel runs it in place and goes straight back to the parent. This is the **leaf rule**.
- **The loop is not a Mojo loop.** `WHILE` checks its condition once each time it is resumed.
- **Between any two ticks, the whole state is data**: the stack, the documents and the pending directive.

### The code behind `WHILE`

This is essentially all of it, lightly trimmed:

```mojo
def _while_step(mut ctx, mut act, node) -> Directive:
    if not ctx.eval_bool(x_child(node, 0)):
        return Directive(DIRECTIVE_DONE)
    var body = _child_by_tag(node, "BODY")
    if not body:
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PUSH, body.value().nodeId())
```

`exec` answers `STAY`, so that an activation is opened. `enter` and `resume` both call `_while_step`. `IF` is simpler still: evaluate the condition, then `PUSH` either `THEN` or `ELSE`.

## 10. Trace two: when something goes wrong

```xml
<workflow name="safe" version="1">
  <TRY>
    <BODY>
      <SET path="q"><QUOT><NUM>1</NUM><NUM>0</NUM></QUOT></SET>
      <SET path="never"><TEXT>x</TEXT></SET>
    </BODY>
    <CATCH code="arith"><SET path="error"><TEXT>handled</TEXT></SET></CATCH>
    <FINALLY><SET path="done"><TEXT>always</TEXT></SET></FINALLY>
  </TRY>
</workflow>
```

| Tick | What happens | Stack afterwards |
| --- | --- | --- |
| start | workflow asks for `TRY` | workflow |
| 1 | `TRY` asks for `BODY` | workflow, TRY |
| 2 | `BODY` asks for `SET q` | workflow, TRY, BODY |
| 3 | Dividing by zero raises an `arith` fault. `BODY` passes; `TRY` catches and asks for `CATCH` | workflow, TRY |
| 4 | `CATCH` asks for its `SET` | workflow, TRY, CATCH |
| 5 | `error` is written; `CATCH` is done | workflow, TRY, CATCH |
| 6 | `TRY` resumes and asks for `FINALLY` | workflow, TRY |
| 7 | `FINALLY` asks for its `SET` | workflow, TRY, FINALLY |
| 8 | `done` is written; `FINALLY` is done | workflow, TRY, FINALLY |
| 9 | `TRY` resumes and is done | workflow, TRY |
| 10 | workflow resumes and is done | workflow |
| 11 | Program finished | empty |

The final data holds `error=handled` and `done=always`. There is no `never` and no `q`.

The way out is called **unwinding**. The kernel takes activations off the top, one by one, and asks each whether it handles this exit. Most answer `PASS`. `RETURN`, `BREAK` and faults all travel this way, which is why `FINALLY` runs for every one of them.

Not everything can be caught. Programs may catch `type`, `arith`, `path`, `native` and `user` faults. Running out of fuel is not catchable, so a program cannot ignore its limits.

## 11. Trace three: leaving the machine

This is where keeping our own stack pays off.

```xml
<workflow name="ping" version="1">
  <SET path="before"><TEXT>yes</TEXT></SET>
  <INVOKE_STATIC name="Echo" into="reply">
    <TEXT>&lt;p&gt;ping&lt;/p&gt;</TEXT>
  </INVOKE_STATIC>
  <SET path="after"><GET path="reply"/></SET>
</workflow>
```

`INVOKE_STATIC` calls a **native**: a function registered by the host. Some natives are pure and run at once. Others touch the world, and these become **effects**.

| Tick | What happens | Stack afterwards |
| --- | --- | --- |
| start | workflow asks for `SET before` | workflow(c=1) |
| 1 | `before` is written; workflow asks for `INVOKE_STATIC` | workflow(c=2) |
| 2 | The tag builds a request, sets `s0=1` to mean "waiting", answers `YIELD` | workflow, INVOKE\_STATIC |
| 3 | The kernel parks. Status is now `EFFECT` | workflow, INVOKE\_STATIC |

The machine has done no I/O. It has only described what it wants:

```xml
<invoke id="0" name="Echo"><in>&lt;p&gt;ping&lt;/p&gt;</in></invoke>
```

### Saving the parked machine

At this point the machine can be written out as a **snapshot**. Here is a real one, heavily shortened:

```xml
<snapshot version="2">
  <program units_hash="3704975360517388084" .../>
  <machine status="3" steps="6" ...>
    <pending_effect kind="0" seq="0">...</pending_effect>
  </machine>
  <ctx><data><data><before>yes</before></data></data> ...</ctx>
  <stack>
    <activation node="0" cursor="2" .../>
    <activation node="4" cursor="0" s0="1" .../>
  </stack>
</snapshot>
```

The step counts here are higher than the tick numbers because of the stop-and-go method used to record the trace (section 13).

The program itself is not in the snapshot, only its fingerprints. To restore, you build the same program again and call `decode_machine_snapshot`. If the code or the tag tables have changed, the restore is refused.

### Resuming

The host does the work and hands back an answer with `resume_effect`. In this run the host answered `pong`. The machine calls `resume` on the waiting tag, which sees `s0=1`, writes the answer to `reply` and says `DONE`. The next statement copies it:

```text
before=yes  reply=pong  after=pong
```

The program cannot tell whether the answer took a microsecond or a week, or whether it is now running in a different process. And because every outside fact arrives this way, a host that records the answers can **replay** a run.

A host can also answer with `resume_fault`, which unwinds like any other fault, so `TRY` and `CATCH` work for failed calls too.

## 12. Adding your own tag

The kernel has no list of tag names, so you can add one from outside. Here is `UNLESS`, which runs its body only when the condition is false:

```mojo
def unless_exec(mut ctx: TagCtx, mut act: Activation,
                node: XMLform) raises -> Directive:
    if ctx.eval_bool(node.child(0)):
        return Directive(DIRECTIVE_DONE)
    return Directive(DIRECTIVE_PUSH, node.child(1).nodeId())

var reg = embedding_authoring_registry()
reg.set_provider("demo", "1")
reg.register_op(OpSpec("UNLESS", "", "E BODY", exec=unless_exec))
# build the Program with reg.freeze()
```

With the condition `1 == 2`, the body runs. No `resume` is needed: the default answers `DONE`.

## 13. Try it yourself

Requires Mojo 1.3.0 or newer and pixi.

```bash
git clone https://github.com/ratulb/mxlang
cd mxlang
pixi install
pixi run mxrun examples/hello.xml --data examples/hello_data.xml
```

To watch a program tick by tick, give the machine no fuel at first, then one unit at a time:

```mojo
# `program` is a parsed XMLform, as in examples/wf_demo.mojo;
# STATUS_SUSPENDED comes from mxlang.
var m = Machine(program^, XMLform.parse("<data/>"), embedding_registry(),
                limits=MachineLimits(fuel=0))
m.run()                          # starts, then suspends at once
while m.status == STATUS_SUSPENDED:
    # inspect m.stack, m.pending and m.data() here
    m.run_slice(1)               # one more tick
```

The traces above were recorded this way.

## 14. Recap

1. An interpreter walks a tree and does what each node says.
2. A simple one hides its position in the host language's call stack.
3. mxlang keeps that position in its own stack of small records.
4. Tags decide, by returning directives. The kernel only applies them.
5. Because the position is data, the machine can stop, be saved and continue.
6. Because all I/O is an effect, the host stays in control.

To go further, read `docs/DESIGN.md` for the full contract, `docs/TAGS.md` for every tag, and `mxlang/activation_loop.mojo` for the kernel.