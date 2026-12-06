# Canonical capability vocabulary.
#
# Source, manifests, policy, and snapshots use names. Bits are an internal
# frozen encoding used by the mask checks; extensions register names here rather
# than defining their own numeric constants.

comptime CAP_PURE = 1
comptime CAP_READ = 2
comptime CAP_WRITE = 4
comptime CAP_EXEC = 8
comptime CAP_NET = 16
comptime CAP_IPC = 32
comptime CAP_ALL = CAP_PURE | CAP_READ | CAP_WRITE | CAP_EXEC | CAP_NET | CAP_IPC


struct Capability(Copyable, Movable):
    var name: String
    var bit: Int

    def __init__(out self, name: String, bit: Int):
        self.name = name.copy()
        self.bit = bit


struct CapabilitySet(Movable):
    var caps: List[Capability]

    def __init__(out self):
        self.caps = List[Capability]()

    def add(mut self, var capability: Capability):
        self.caps.append(capability^)

    def bit_for(self, name: String) raises -> Int:
        for cap in self.caps:
            if cap.name == name:
                return cap.bit
        raise Error("unknown capability '" + name + "'")

    def has(self, name: String) -> Bool:
        for cap in self.caps:
            if cap.name == name:
                return True
        return False

    def mask_for(self, names: List[String]) raises -> Int:
        var mask = 0
        for name in names:
            mask |= self.bit_for(name)
        return mask

    def mask(self) -> Int:
        var mask = 0
        for cap in self.caps:
            mask |= cap.bit
        return mask

    def allows(self, required: Int) -> Bool:
        return caps_allows(required, self.mask())

    def names(self) -> List[String]:
        var out = List[String]()
        for cap in self.caps:
            out.append(cap.name.copy())
        return out^

    def mask_from_text(self, spec: String) raises -> Int:
        if spec == "all":
            return self.mask()
        var mask = 0
        for part in spec.split(","):
            var name = String(String(part).strip())
            if name.byte_length() == 0 or name == "none":
                continue
            mask |= self.bit_for(name)
        return mask


def standard_capabilities() -> CapabilitySet:
    var caps = CapabilitySet()
    caps.add(Capability("pure", CAP_PURE))
    caps.add(Capability("read", CAP_READ))
    caps.add(Capability("write", CAP_WRITE))
    caps.add(Capability("exec", CAP_EXEC))
    caps.add(Capability("net", CAP_NET))
    caps.add(Capability("ipc", CAP_IPC))
    return caps^


def caps_allows(required: Int, allowed: Int) -> Bool:
    return (required & allowed) == required


def parse_capability_mask(spec: String) raises -> Int:
    var caps = standard_capabilities()
    return caps.mask_from_text(spec)
