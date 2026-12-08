"""Run the MANIFEST-driven task corpus in `tasks/` through the target kernel.

    pixi run test-tasks
    pixi run tasks-update      # only with explicit approval

Each case is `tasks/<name>/` with `program.xml`, `input.xml`, optional
`rules.xml`, and `expected.xml`. Grading compares status, fault code, and the
canonical `<result>`; scratch data is not graded.
"""
from std.sys import argv

from mxtree import XMLform
from mxlang import NativeCtx, all_capabilities, replace_root_contents, x_tag
from mxlang.runner import InvokeHandler, baseline_native_table, run_case


def read_text(path: String) raises -> String:
    with open(path, "r") as handle:
        return handle.read()


def canonical_result(text: String) raises -> String:
    if text.byte_length() == 0:
        return String("")
    return XMLform.parse(text).toString()


def expected_parts(xml: String) raises -> Tuple[String, String, String]:
    var doc = XMLform.parse(xml)
    var status = doc.getAttribute("status", "")
    var fault = doc.getAttribute("fault", "")
    var result_text = String("")
    for child in doc:
        if x_tag(child) == "result":
            result_text = child.toString()
    return status^, fault^, result_text^


def response_parts(xml: String) raises -> Tuple[String, String, String]:
    var doc = XMLform.parse(xml)
    var status = doc.getAttribute("status", "")
    var fault = String("")
    var result_text = String("")
    for child in doc:
        if x_tag(child) == "error":
            fault = child.getAttribute("code", "")
        elif x_tag(child) == "payload":
            for inner in child:
                if x_tag(inner) == "result":
                    result_text = inner.toString()
    return status^, fault^, result_text^


def response_detail(xml: String) raises -> String:
    var doc = XMLform.parse(xml)
    for child in doc:
        if x_tag(child) == "error":
            return child.getAttribute("message", "")
    return String("")


def make_expected(status: String, fault: String, result_xml: String) raises -> String:
    var expected = XMLform("expected")
    _ = expected.setAttribute("status", status)
    if fault.byte_length() > 0:
        _ = expected.setAttribute("fault", fault)
    var result_node = expected.addElement("result")
    if result_xml.byte_length() > 0:
        replace_root_contents(result_node, XMLform.parse(result_xml))
    return expected.toString(pretty=True)


def read_rules(path: String) raises -> String:
    try:
        return read_text(path)
    except e:
        _ = e
        return String("<xrules/>")


def main() raises:
    var args = argv()
    var update = len(args) > 1 and String(args[1]) == "--update"
    var passed = 0
    var failed = 0
    with open("tasks/MANIFEST", "r") as manifest:
        for line in manifest.read().split("\n"):
            var name = String(line)
            if name.byte_length() == 0 or String(name).startswith("#"):
                continue
            var base = String("tasks/") + name + "/"
            var program_xml = read_text(base + "program.xml")
            var input_xml = read_text(base + "input.xml")
            var rules_xml = read_rules(base + "rules.xml")
            var expected_xml = read_text(base + "expected.xml")
            var handler = InvokeHandler(
                baseline_native_table(), all_capabilities(), NativeCtx(base)
            )
            var envelope = run_case(
                program_xml,
                input_xml,
                rules_xml,
                all_capabilities(),
                False,
                handler,
            )
            var got = response_parts(envelope[0])
            var want = expected_parts(expected_xml)
            if update:
                with open(base + "expected.xml", "w") as expected_file:
                    expected_file.write(make_expected(got[0], got[1], got[2]))
                continue
            var got_result = canonical_result(got[2])
            var want_result = canonical_result(want[2])
            var ok = (
                got[0] == want[0]
                and got[1] == want[1]
                and got_result == want_result
            )
            if ok:
                passed += 1
                print("PASS  " + name)
            else:
                failed += 1
                print("FAIL  " + name)
                var detail = response_detail(envelope[0])
                print(
                    String("  status got=")
                    + got[0]
                    + " fault="
                    + got[1]
                    + " want="
                    + want[0]
                    + " fault="
                    + want[1]
                )
                if detail.byte_length() > 0:
                    print(String("  detail ") + detail)
                print(
                    String("  result got=[")
                    + got_result
                    + "] want=["
                    + want_result
                    + "]"
                )
    print(String("tasks: ") + String(passed) + " passed, " + String(failed) + " failed")
    if failed > 0:
        raise Error(String(failed) + " task(s) failed")
