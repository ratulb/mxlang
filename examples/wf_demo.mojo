"""Run a straight-line workflow and print its output and final data.

    pixi run mojo run -I . examples/wf_demo.mojo
"""
from mxtree import XMLform
from mxlang import Machine, embedding_registry


def main() raises:
    var program = XMLform.parse(
        "<workflow name='demo' version='1'>"
        "<SET path='sum'><NUM>0</NUM></SET>"
        "<FOR var='i'><FROM><NUM>1</NUM></FROM><TO><NUM>10</NUM></TO><BODY>"
        "<IF><EQ><MOD><GET path='i'/><NUM>2</NUM></MOD><NUM>0</NUM></EQ>"
        "<THEN><SET path='sum'><ADD><GET path='sum'/><GET path='i'/></ADD></SET></THEN></IF>"
        "</BODY></FOR>"
        "<PRINT><CONCAT><TEXT>sum of evens 1..10 = </TEXT><GET path='sum'/></CONCAT></PRINT>"
        "</workflow>"
    )
    var data = XMLform.parse("<data/>")
    var machine = Machine(program, data, embedding_registry())
    machine.run()
    print(machine.output_text())
    print(data.toString())
    print("steps:", machine.steps)
