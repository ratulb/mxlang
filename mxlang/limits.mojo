# `mxlang::MachineLimits`: the kernel's resource envelope for one machine run.
#
# Limits are plain kernel data: no I/O, no provider knowledge. A host passes
# them at construction and may override them per run slice. `fuel` bounds the
# kernel steps, `max_call_depth` bounds the activation stack, and
# `max_output_bytes` bounds everything the machine emits as output text.

comptime DEFAULT_FUEL = 100000
comptime DEFAULT_MAX_CALL_DEPTH = 1000
comptime DEFAULT_MAX_OUTPUT_BYTES = 1048576


struct MachineLimits(Copyable, Movable, ImplicitlyCopyable):
    var fuel: Int
    var max_call_depth: Int
    var max_output_bytes: Int

    def __init__(
        out self,
        fuel: Int = DEFAULT_FUEL,
        max_call_depth: Int = DEFAULT_MAX_CALL_DEPTH,
        max_output_bytes: Int = DEFAULT_MAX_OUTPUT_BYTES,
    ):
        self.fuel = fuel
        self.max_call_depth = max_call_depth
        self.max_output_bytes = max_output_bytes
