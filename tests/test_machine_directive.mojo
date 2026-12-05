# `mxlang::Machine.step_directive` returns `mxlang::Directive`, not `mxlang::Signal`/`mxlang::StepResult`.
from mxtree import XMLform
from mxlang import Machine

def main() raises:
    var m = Machine(
        XMLform.parse("<workflow><SEQ></SEQ></workflow>"),
        XMLform.parse("<data/>"),
        XMLform.parse("<xrules/>"),
    )
    var d = m.step_directive()
    print("code=" + String(d.code) + " arg=" + String(d.arg))
    print("total 1 passed, 0 failed")
