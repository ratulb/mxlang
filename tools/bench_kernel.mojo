# Kernel throughput benchmark: a fixed workload, reported as steps/second.
#
# Each workload builds its program before the timer starts, so the numbers
# measure the activation loop (dispatch, push/pop, expressions, scope lookup,
# effect parking/resume), not parsing or validation. Best-of-N reduces noise.
#
#     pixi run bench-kernel
from std.time import perf_counter_ns

from mxtree import XMLform

from mxlang import (
    STATUS_DONE,
    STATUS_EFFECT,
    Echo,
    EffectResult,
    Machine,
    Program,
    Value,
    embedding_authoring_registry,
)


def machine_of(units: List[String], natives: Bool) raises -> Machine:
    var sources = List[XMLform]()
    for unit in units:
        sources.append(XMLform.parse(unit))
    var registry = embedding_authoring_registry()
    if natives:
        registry.register_native[Echo]()
    var program = Program(sources^, registry.freeze())
    return Machine(program^, XMLform.parse("<data/>"))


def now_ns() -> Int:
    return Int(perf_counter_ns())


def report(name: String, steps: Int, best_ns: Int):
    var per_sec = steps * 1_000_000_000 // best_ns
    var ns_per_step = best_ns // steps
    print(
        "bench "
        + name
        + " steps="
        + String(steps)
        + " ns="
        + String(best_ns)
        + " steps_per_sec="
        + String(per_sec)
        + " ns_per_step="
        + String(ns_per_step)
    )


def bench_pure(reps: Int) raises -> Tuple[Int, Int]:
    var program = (
        "<workflow name='bench' version='1'>"
        "<SET path='i'><NUM>0</NUM></SET>"
        "<SET path='acc'><NUM>1</NUM></SET>"
        "<WHILE><LT><GET path='i'/><NUM>1000</NUM></LT><BODY>"
        "<SET path='acc'><MOD><ADD><MUL><GET path='acc'/><NUM>3</NUM></MUL>"
        "<GET path='i'/></ADD><NUM>1000003</NUM></MOD></SET>"
        "<SET path='i'><ADD><GET path='i'/><NUM>1</NUM></ADD></SET>"
        "</BODY></WHILE>"
        "</workflow>"
    )
    var units = List[String]()
    units.append(program)
    var best = -1
    var steps = 0
    for _ in range(reps):
        var m = machine_of(units, natives=False)
        var start = now_ns()
        m.run()
        var elapsed = now_ns() - start
        if m.status != STATUS_DONE:
            raise Error("bench pure did not finish")
        steps = m.steps
        if best < 0 or elapsed < best:
            best = elapsed
    return (steps, best)


def bench_calls(reps: Int) raises -> Tuple[Int, Int]:
    var rules = (
        "<xrules><xrule name='countdown' params='n'>"
        "<IF><GT><GET path='n'/><NUM>0</NUM></GT>"
        "<THEN>"
        "<CALL rule='countdown' into='r'>"
        "<ARG name='n'><SUB><GET path='n'/><NUM>1</NUM></SUB></ARG>"
        "</CALL>"
        "<RETURN><ADD><GET path='r'/><NUM>1</NUM></ADD></RETURN>"
        "</THEN>"
        "<ELSE><RETURN><NUM>1</NUM></RETURN></ELSE>"
        "</IF></xrule></xrules>"
    )
    var units = List[String]()
    units.append(
        "<workflow name='bench' version='1'>"
        "<CALL rule='countdown' into='z'>"
        "<ARG name='n'><NUM>100</NUM></ARG></CALL>"
        "</workflow>"
    )
    units.append(rules)
    var best = -1
    var steps = 0
    for _ in range(reps):
        var m = machine_of(units, natives=False)
        var start = now_ns()
        m.run()
        var elapsed = now_ns() - start
        if m.status != STATUS_DONE:
            raise Error("bench calls did not finish")
        steps = m.steps
        if best < 0 or elapsed < best:
            best = elapsed
    return (steps, best)


def bench_effects(reps: Int) raises -> Tuple[Int, Int]:
    var program = (
        "<workflow name='bench' version='1'>"
        "<SET path='i'><NUM>0</NUM></SET>"
        "<WHILE><LT><GET path='i'/><NUM>200</NUM></LT><BODY>"
        "<INVOKE_STATIC name='Echo' into='r'>"
        "<TEXT>&lt;p/&gt;</TEXT></INVOKE_STATIC>"
        "<SET path='i'><ADD><GET path='i'/><NUM>1</NUM></ADD></SET>"
        "</BODY></WHILE>"
        "</workflow>"
    )
    var units = List[String]()
    units.append(program)
    var best = -1
    var steps = 0
    for _ in range(reps):
        var m = machine_of(units, natives=True)
        var result = EffectResult.from_value(Value.from_text("<ok/>"))
        var start = now_ns()
        m.run()
        while m.status == STATUS_EFFECT:
            m.resume_effect(result.copy())
        var elapsed = now_ns() - start
        if m.status != STATUS_DONE:
            raise Error("bench effects did not finish")
        steps = m.steps
        if best < 0 or elapsed < best:
            best = elapsed
    return (steps, best)


def bench_install(reps: Int) raises -> Tuple[Int, Int, Int, Int]:
    var body = String("")
    for i in range(500):
        body += "<SET path='x" + String(i) + "'><NUM>1</NUM></SET>"
    var source = XMLform.parse("<workflow name='bench' version='1'>" + body + "</workflow>")
    var frozen = embedding_authoring_registry().freeze()
    var data = XMLform.parse("<data/>")
    var best_program = -1
    var best_machine = -1
    var best_reuse = -1
    for _ in range(reps):
        var sources = List[XMLform]()
        sources.append(source.copy())
        var start = now_ns()
        var program = Program(sources^, frozen)
        var mid = now_ns()
        var m = Machine(program^, data.copy())
        var end = now_ns()
        var code = m.code_handle()
        var t3 = now_ns()
        var reused = Machine(code.copy(), data.copy())
        var t4 = now_ns()
        _ = reused
        if best_program < 0 or mid - start < best_program:
            best_program = mid - start
        if best_machine < 0 or end - mid < best_machine:
            best_machine = end - mid
        if best_reuse < 0 or t4 - t3 < best_reuse:
            best_reuse = t4 - t3
    return (500, best_program, best_machine, best_reuse)


def main() raises:
    var warmup = bench_pure(1)
    _ = warmup
    var pure = bench_pure(5)
    report("pure_loop", pure[0], pure[1])
    var calls = bench_calls(5)
    report("call_recursion", calls[0], calls[1])
    var effects = bench_effects(5)
    report("effect_churn", effects[0], effects[1])
    var install = bench_install(20)
    print(
        "bench install nodes="
        + String(install[0])
        + " program_ns="
        + String(install[1])
        + " machine_ns="
        + String(install[2])
        + " reuse_ns="
        + String(install[3])
    )
