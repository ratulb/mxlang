from mxtree import XMLform
from .numbers import Value


comptime EFFECT_VALUE = 0
comptime EFFECT_TREE = 1

comptime EFFECT_PART_VALUE = 0
comptime EFFECT_PART_TREE = 1


struct EffectPart(Copyable, Movable):
    """One named target of a multi-target effect result.

    The name is the target path the driver must write. A DB GET returns the
    body tree at `into`, `found` at `found_into`, and `rev` at `rev_into` as
    three parts, so the machine never parses a wrapper tree.
    """

    var name: String
    var kind: Int
    var value: Value
    var tree: Optional[XMLform]

    def __init__(out self):
        self.name = String()
        self.kind = EFFECT_PART_VALUE
        self.value = Value()
        self.tree = Optional[XMLform]()

    def is_tree(self) -> Bool:
        return self.kind == EFFECT_PART_TREE


struct EffectResult(Copyable, Movable):
    var kind: Int
    var value: Value
    var tree: Optional[XMLform]
    var parts: List[EffectPart]

    def __init__(out self):
        self.kind = EFFECT_VALUE
        self.value = Value()
        self.tree = Optional[XMLform]()
        self.parts = List[EffectPart]()

    @staticmethod
    def from_value(value: Value) -> EffectResult:
        var result = EffectResult()
        result.kind = EFFECT_VALUE
        result.value = value.copy()
        return result^

    @staticmethod
    def from_tree(tree: XMLform) raises -> EffectResult:
        var result = EffectResult()
        result.kind = EFFECT_TREE
        result.tree = Optional[XMLform](tree.clone())
        return result^

    @staticmethod
    def from_parts(var parts: List[EffectPart]) -> EffectResult:
        var result = EffectResult()
        result.parts = parts^
        return result^

    def is_tree(self) -> Bool:
        return self.kind == EFFECT_TREE

    def has_parts(self) -> Bool:
        return len(self.parts) > 0

    def add_value(mut self, name: String, value: Value):
        var part = EffectPart()
        part.name = name.copy()
        part.kind = EFFECT_PART_VALUE
        part.value = value.copy()
        self.parts.append(part^)

    def add_tree(mut self, name: String, tree: XMLform) raises:
        var part = EffectPart()
        part.name = name.copy()
        part.kind = EFFECT_PART_TREE
        part.tree = Optional[XMLform](tree.clone())
        self.parts.append(part^)

    def part(self, name: String) -> Optional[EffectPart]:
        for part in self.parts:
            if part.name == name:
                return part.copy()
        return None

    def canonical(self) raises -> String:
        if self.kind == EFFECT_TREE:
            return self.tree.value().toString()
        return self.value.canonical()


def effect_result_from_out(output_doc: XMLform) raises -> EffectResult:
    for _ in output_doc.attributeNames():
        return EffectResult.from_tree(output_doc.clone())
    for _ in output_doc.children():
        return EffectResult.from_tree(output_doc.clone())
    return EffectResult.from_value(Value.from_text(output_doc.text()))
