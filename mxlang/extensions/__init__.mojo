# `mxlang::extensions`: provider tag sets that live outside the kernel.
#
# Each extension is an independent `Registry` contributor. The composition root
# merges them (`mxlang.composition.merge_registries`) and freezes once. Nothing
# here is global: providers are plain values built on demand.
from .db_tags import (
    DB_EFFECT,
    DB_READ_CAP,
    DB_SUBCODE_INTEGRITY,
    DB_SUBCODE_MISSING,
    DB_WRITE_CAP,
    DbTags,
    db_capabilities,
)
from .actor_tags import (
    ACTOR_SEND_CAP,
    ACTOR_SUBCODE_CONFLICT,
    ACTOR_SUBCODE_TRANSIENT,
    MESSAGE_EFFECT,
    ActorTags,
    actor_capabilities,
)
