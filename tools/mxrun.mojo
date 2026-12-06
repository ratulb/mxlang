"""Run one workflow program through the target kernel.

Usage:
    mxrun program.xml [--data d.xml] [--rules r.xml] [--trace]
                      [--allow pure,read,write,exec,net,all] [--root DIR]

Prints one <RESPONSE> XML envelope on stdout. Trace lines go to stderr.
Effects are resolved in-process through the built-in invokable table; there is
no actor, service, or database host here.
"""
from std.sys import argv

from mxlang import (
    CAP_ALL,
    CAP_EXEC,
    CAP_IPC,
    CAP_NET,
    CAP_PURE,
    CAP_READ,
    CAP_WRITE,
    NativeCtx,
)
from mxlang.runner import (
    InvokeHandler,
    baseline_native_table,
    failure_envelope,
    run_case,
)


def usage() -> String:
    return String(
        "usage: mxrun program.xml [--data d.xml] [--rules r.xml] [--trace] "
        + "[--allow pure,read,write,exec,net,all] [--root DIR]"
    )


def allow_caps(spec: String) raises -> Int:
    if spec == "all":
        return CAP_ALL
    var caps = 0
    for part in spec.split(","):
        var name = String(part).strip()
        if name == "pure":
            caps = caps | CAP_PURE
        elif name == "read":
            caps = caps | CAP_READ
        elif name == "write":
            caps = caps | CAP_WRITE
        elif name == "exec":
            caps = caps | CAP_EXEC
        elif name == "net":
            caps = caps | CAP_NET
        elif name == "ipc":
            caps = caps | CAP_IPC
        elif name == "none":
            continue
        elif name.byte_length() > 0:
            raise Error(String("unknown capability '") + name + "'")
    return caps


def read_text(path: String) raises -> String:
    with open(path, "r") as handle:
        return handle.read()


def main() raises:
    var args = argv()
    if len(args) < 2:
        raise Error(usage())
    var program_path = String(args[1])
    var data_path = String("")
    var rules_path = String("")
    var allow = String("pure")
    var root = String(".")
    var trace = False
    var i = 2
    while i < len(args):
        var arg = String(args[i])
        if arg == "--trace":
            trace = True
            i += 1
        elif arg == "--data":
            if i + 1 >= len(args):
                raise Error(usage())
            data_path = String(args[i + 1])
            i += 2
        elif arg == "--rules":
            if i + 1 >= len(args):
                raise Error(usage())
            rules_path = String(args[i + 1])
            i += 2
        elif arg == "--allow":
            if i + 1 >= len(args):
                raise Error(usage())
            allow = String(args[i + 1])
            i += 2
        elif arg == "--root":
            if i + 1 >= len(args):
                raise Error(usage())
            root = String(args[i + 1])
            i += 2
        else:
            raise Error(String("unknown argument '") + arg + "': " + usage())
    var program_xml = read_text(program_path)
    var data_xml = String("<data/>")
    if data_path.byte_length() > 0:
        data_xml = read_text(data_path)
    var rules_xml = String("")
    if rules_path.byte_length() > 0:
        rules_xml = read_text(rules_path)
    var caps = allow_caps(allow)
    var table = baseline_native_table()
    var handler = InvokeHandler(table, caps, NativeCtx(root))
    var result = run_case(program_xml, data_xml, rules_xml, caps, trace, handler)
    print(result[0])
    if result[1]:
        raise Error("mxrun: workflow failed")
