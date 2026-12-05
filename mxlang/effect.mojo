# `mxlang::KernelEffect` v1: the target slim effect `{kind, payload, seq}`.
#
# Transitional name: the legacy wide `mxlang::Effect` still lives in
# `registry.mojo` with `request/into/scope/generation/effect_id/effect_seq`.
# When the legacy engine is retired this becomes `mxlang::Effect`. `into`,
# `scope`, `generation`, and `effect_id` deliberately leave the kernel; the
# issuing tag's `resume` places the result and the host owns machine identity.
from mxtree import XMLform


struct KernelEffect(Copyable, Movable):
    var kind: Int
    var payload: XMLform
    var seq: Int

    def __init__(out self, kind: Int, payload: XMLform, seq: Int):
        self.kind = kind
        self.payload = payload.copy()
        self.seq = seq
