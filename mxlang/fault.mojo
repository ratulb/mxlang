from mxtree import XMLform
from .common import (
    STATUS_ABORTED,
    x_tag,
    STATUS_DONE,
    STATUS_EFFECT,
    STATUS_FAULTED,
    STATUS_RUNNING,
    STATUS_SUSPENDED,
)


struct Fault(Movable):
    var code: String
    var subcode: String
    var message: String
    var detail: String
    var line: Int
    var col: Int
    var tag: String
    var node: Optional[XMLform]
    var step: Int

    def __init__(out self):
        self.code = String("")
        self.subcode = String("")
        self.message = String("")
        self.detail = String("")
        self.line = -1
        self.col = -1
        self.tag = String("")
        self.node = Optional[XMLform]()
        self.step = -1

    def copy(self) -> Fault:
        var out = Fault()
        out.code = self.code.copy()
        out.subcode = self.subcode.copy()
        out.message = self.message.copy()
        out.detail = self.detail.copy()
        out.line = self.line
        out.col = self.col
        out.tag = self.tag.copy()
        out.node = Optional[XMLform]()
        if self.node:
            out.node = Optional[XMLform](self.node.value().copy())
        out.step = self.step
        return out^

    def with_subcode(mut self, subcode: String) -> Fault:
        """Return a copy carrying a structured subcode (DB: conflict, transient, ...)."""
        var out = Fault()
        out.code = self.code.copy()
        out.subcode = subcode.copy()
        out.message = self.message.copy()
        out.detail = self.detail.copy()
        out.line = self.line
        out.col = self.col
        out.tag = self.tag.copy()
        out.node = Optional[XMLform]()
        if self.node:
            out.node = Optional[XMLform](self.node.value().copy())
        out.step = self.step
        return out^


def status_bit(status: Int) -> Int:
    return 1 << status


def status_successor_table() -> List[Int]:
    var out = List[Int]()
    out.append(
        status_bit(STATUS_RUNNING)
        | status_bit(STATUS_DONE)
        | status_bit(STATUS_FAULTED)
        | status_bit(STATUS_EFFECT)
        | status_bit(STATUS_SUSPENDED)
        | status_bit(STATUS_ABORTED)
    )
    out.append(
        status_bit(STATUS_RUNNING) | status_bit(STATUS_DONE) | status_bit(STATUS_ABORTED)
    )
    out.append(
        status_bit(STATUS_RUNNING) | status_bit(STATUS_FAULTED) | status_bit(STATUS_ABORTED)
    )
    out.append(
        status_bit(STATUS_RUNNING) | status_bit(STATUS_EFFECT) | status_bit(STATUS_ABORTED)
    )
    out.append(
        status_bit(STATUS_RUNNING)
        | status_bit(STATUS_FAULTED)
        | status_bit(STATUS_SUSPENDED)
        | status_bit(STATUS_ABORTED)
    )
    out.append(status_bit(STATUS_RUNNING) | status_bit(STATUS_ABORTED))
    return out^


def status_allows(source: Int, target: Int) -> Bool:
    if target < 0 or source < 0:
        return False
    var table = status_successor_table()
    if source >= len(table) or target >= len(table):
        return False
    return (table[source] & status_bit(target)) != 0


def fault_code(message: String) -> String:
    var     codes = List[String]()
    codes.append("user")
    codes.append("native")
    codes.append("denied")
    codes.append("static")
    codes.append("arith")
    codes.append("type")
    codes.append("path")
    codes.append("depth")
    codes.append("budget")
    codes.append("limit")
    codes.append("state")
    codes.append("rule")
    codes.append("unknown")
    for code in codes:
        if (code + ":") in message:
            return code.copy()
    if "maximum" in message:
        return String("limit")
    return String("error")


def native_fault_code(message: String) -> String:
    var code = fault_code(message)
    if code == "error":
        return String("native")
    return code^


def is_catchable(code: String) -> Bool:
    return (
        code == "type"
        or code == "arith"
        or code == "path"
        or code == "native"
        or code == "user"
        or code == "unknown"
    )



def fault_detail(message: String) -> String:
    var code = fault_code(message)
    var prefix = code + String(": ")
    var body = message.copy()
    if body.startswith(prefix):
        var parts = body.split(prefix)
        if len(parts) > 1:
            var _tmp = parts[1]
            var _new = String(_tmp)
            body = _new
    var step_parts = body.split(String(" [step "))
    if len(step_parts) > 1:
        var _tmp = step_parts[0]
        var _new = String(_tmp)
        body = _new
    var id_parts = body.split(String(" id="))
    if len(id_parts) > 1:
        var _tmp = id_parts[0]
        var _new = String(_tmp)
        body = _new
    var tag_parts = body.split(String(" in <"))
    if len(tag_parts) > 1:
        var _tmp = tag_parts[0]
        var _new = String(_tmp)
        body = _new
    var at_parts = body.split(String(" at "))
    if len(at_parts) > 1:
        var suffix = at_parts[len(at_parts) - 1].copy()
        if String(":") in suffix:
            var _tmp = at_parts[0]
            var _new = String(_tmp)
            body = _new
    return body^


def make_fault(message: String, node: Optional[XMLform], step: Int) raises -> Fault:
    var out = Fault()
    out.code = fault_code(message)
    out.message = message.copy()
    out.detail = fault_detail(message)
    if node:
        out.node = Optional[XMLform](node.value().copy())
        var pos = node.value().position()
        if pos:
            out.line = pos.value()[0]
            out.col = pos.value()[1]
        out.tag = x_tag(node.value())
    out.step = step
    return out^
