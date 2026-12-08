# `mxlang::composition`: merge independent authoring registries.
#
# The composition root builds one `Registry` per extension and merges them
# before `freeze()`. There is no global registry and no singleton: every
# `Registry` is a value, `merge_registries` returns a new value, and the inputs
# are left untouched.
#
# Merge rules (freeze is the validator):
#   * op specs are concatenated; `freeze()` sorts by tag and rejects a
#     duplicate tag, so two providers claiming one tag fail closed;
#   * native specs are concatenated; a duplicate native name is rejected while
#     building the merged table, and `freeze()` re-checks across providers;
#   * effect names are a union (a name is the effect identity);
#   * symbol sources are concatenated;
#   * capability declarations are concatenated; a name declared by two
#     providers is a hard duplicate error at merge time;
#   * `allowed_caps` is the intersection (least privilege), so an extension
#     that declares a narrower policy cannot be widened by merging.
from .capability import intersect_capabilities
from .registry import Registry
from .invokables import InvokableTable


def merge_registries(base: Registry, extra: Registry) raises -> Registry:
    var natives = base.invokable.entries.copy()
    for i in range(len(extra.invokable.entries)):
        natives.append(extra.invokable.entries[i].copy())
    var merged = Registry(
        InvokableTable(natives^),
        intersect_capabilities(base.allowed_caps, extra.allowed_caps),
    )
    merged.register_capabilities(base.declared_caps)
    merged.register_capabilities(extra.declared_caps)
    for i in range(len(base.target_specs)):
        merged.register_op(base.target_specs[i].copy())
    for i in range(len(extra.target_specs)):
        merged.register_op(extra.target_specs[i].copy())
    for i in range(len(base.native_specs)):
        merged.register_native(base.native_specs[i].copy())
    for i in range(len(extra.native_specs)):
        merged.register_native(extra.native_specs[i].copy())
    for i in range(len(base.effect_names)):
        _ = merged.register_effect(base.effect_names[i])
    for i in range(len(extra.effect_names)):
        _ = merged.register_effect(extra.effect_names[i])
    for i in range(len(base.symbol_sources)):
        merged.register_symbol_source(base.symbol_sources[i])
    for i in range(len(extra.symbol_sources)):
        merged.register_symbol_source(extra.symbol_sources[i])
    if base.provider.byte_length() > 0:
        merged.provider = base.provider.copy()
        merged.provider_version = base.provider_version.copy()
    elif extra.provider.byte_length() > 0:
        merged.provider = extra.provider.copy()
        merged.provider_version = extra.provider_version.copy()
    return merged^
