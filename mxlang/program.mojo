from std.memory import ArcPointer

from .builtins import builtin_registry
from .common import DOC_PROGRAM, DOC_RULES
from .grammar import make_entry, make_nodes, validate_all
from .binding import Binding, make_binding, make_rule_defs
from .callable import Callable
from .link_check import link_check
from .registry import Registry
from mxtree import XMLform


struct Doc(Movable):
    var tree: XMLform
    var label: Int
    var registry: Registry

    def __init__(out self, tree: XMLform, label: Int, registry: Registry):
        self.tree = tree.copy()
        self.label = label
        self.registry = registry.copy()


struct Program(Movable):
    var program: Doc
    var rules: Optional[Doc]
    var nodes: Dict[String, XMLform]
    var entry: String
    var graph_mode: Bool
    var rule_defs: Dict[String, XMLform]
    var binding: Binding
    var registry: ArcPointer[Registry]
    var symbols: List[Callable]

    def __init__(
        out self,
        program: XMLform,
        rules: Optional[XMLform] = None,
    ) raises:
        var registry = builtin_registry()
        self.registry = ArcPointer(registry^)
        self.program = Doc(program.copy(), DOC_PROGRAM, self.registry[].copy())
        self.rules = Optional[Doc]()
        var rules_tree = Optional[XMLform]()
        if rules:
            self.rules = Doc(rules.value().copy(), DOC_RULES, self.registry[].copy())
            rules_tree = Optional[XMLform](self.rules.value().tree.copy())
        validate_all(self.program.tree, rules_tree, self.registry[].copy())
        self.nodes = make_nodes(self.program.tree)
        self.binding = make_binding(
            self.program.tree, DOC_PROGRAM, self.registry[].copy()
        )
        self.entry = make_entry(self.program.tree, self.nodes)
        self.graph_mode = len(self.nodes) > 0
        self.rule_defs = make_rule_defs(rules_tree)
        self.symbols = List[Callable]()
        link_check(self.symbols)
        self.symbols = List[Callable]()
        link_check(self.symbols)

    def __init__(
        out self,
        program: XMLform,
        rules: Optional[XMLform],
        var registry: Registry,
    ) raises:
        self.registry = ArcPointer(registry^)
        self.program = Doc(program.copy(), DOC_PROGRAM, self.registry[].copy())
        self.rules = Optional[Doc]()
        var rules_tree = Optional[XMLform]()
        if rules:
            self.rules = Doc(rules.value().copy(), DOC_RULES, self.registry[].copy())
            rules_tree = Optional[XMLform](self.rules.value().tree.copy())
        validate_all(self.program.tree, rules_tree, self.registry[].copy())
        self.nodes = make_nodes(self.program.tree)
        self.binding = make_binding(
            self.program.tree, DOC_PROGRAM, self.registry[].copy()
        )
        self.entry = make_entry(self.program.tree, self.nodes)
        self.graph_mode = len(self.nodes) > 0
        self.rule_defs = make_rule_defs(rules_tree)
        self.symbols = List[Callable]()
        link_check(self.symbols)

    def add_symbol(mut self, symbol: Callable) raises:
        var candidate = self.symbols.copy()
        candidate.append(symbol.copy())
        link_check(candidate)
        self.symbols = candidate.copy()

    def link_check(self) raises:
        link_check(self.symbols)
