# `mxlang::standard`: embedder-facing composition of the standard tag sets.
#
# `target_registry()` is the pure kernel core (statements + expressions).
# `embedding_registry()` adds the declaration providers an embedder opts into:
# `Workflow` (`workflow`/`task`/`next`) and `XRule` (`xrules`/`xrule`). Each
# provider registers its own tags, validation, and symbols.
from .activation_loop import target_authoring_registry
from .registry import FrozenRegistry, Registry
from .workflow import Workflow
from .xml_tags import XmlTags
from .xrule import XRule


def embedding_authoring_registry() raises -> Registry:
    var reg = target_authoring_registry()
    Workflow.register(reg)
    XRule.register(reg)
    XmlTags.register(reg)
    return reg^


def embedding_registry() raises -> FrozenRegistry:
    var reg = embedding_authoring_registry()
    return reg.freeze()
