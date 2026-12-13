# `mxlang::extensions`: provider tag sets that live outside the kernel.
#
# Each extension is an independent `Registry` contributor. The composition root
# merges them (`mxlang.composition.merge_registries`) and freezes once. Nothing
# here is global: providers are plain values built on demand.
from .db_tags import (
    DB_EFFECT,
    DB_SUBCODE_INTEGRITY,
    DB_SUBCODE_MISSING,
    DbTags,
    db_capabilities,
)
from .actor_tags import (
    ACTOR_SUBCODE_CONFLICT,
    ACTOR_SUBCODE_TRANSIENT,
    MESSAGE_EFFECT,
    ActorTags,
    actor_capabilities,
)
from .llm_tags import (
    INVOKE_EFFECT,
    LLM_NATIVE,
    LLM_SUBCODE_PROVIDER,
    LlmTags,
    llm_exec,
    llm_resume,
    llm_validate,
)
from .tool_invoke_tags import ToolInvokeTags
