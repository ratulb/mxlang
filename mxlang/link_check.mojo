# `mxlang::link_check`: cross-name facts after resolve; not runtime seventh method.
from .callable import Callable

def link_check(callables: List[Callable]) raises:
    var seen = List[String]()
    for c in callables:
        if c.name.byte_length() == 0:
            raise Error("mxlang::link_check empty callable name")
        if c.kind.byte_length() == 0:
            raise Error("mxlang::link_check empty callable kind '" + c.name + "'")
        if c.unit < 0:
            raise Error("mxlang::link_check bad unit for '" + c.name + "'")
        if c.node < 0:
            raise Error("mxlang::link_check target missing '" + c.name + "'")
        for name in seen:
            if name == c.name:
                raise Error("mxlang::link_check duplicate global '" + c.name + "'")
        seen.append(c.name.copy())
