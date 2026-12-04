"""Run a graph workflow with decision edges.

    pixi run mojo run -I . examples/graph_demo.mojo
"""
from mxtree import XMLform
from mxlang import Machine


def main() raises:
    var program = XMLform.parse(
        "<workflow name='approval' version='1' entry='start'>"
        "<start name='start'>"
        "<SET path='status'><TEXT>new</TEXT></SET>"
        "<next node='route'/>"
        "</start>"
        "<decision name='route'>"
        "<IF><GT><GET path='total'/><NUM>100</NUM></GT>"
        "<THEN><next node='review'/></THEN>"
        "<ELSE><next node='approve'/></ELSE></IF>"
        "</decision>"
        "<node name='review'>"
        "<SET path='status'><TEXT>review</TEXT></SET>"
        "<next node='approve'/>"
        "</node>"
        "<end name='approve'/>"
        "</workflow>"
    )
    var data = XMLform.parse("<data><total>120</total></data>")
    var machine = Machine(program, data)
    machine.run()
    print(data.toString())
    print("steps:", machine.steps)
