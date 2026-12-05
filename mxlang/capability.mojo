# `mxlang::Capability`: named capability maps to a bit. No kernel `CAP_*`.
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

    def add(mut self, capability: Capability):
        self.caps.append(capability^)

    def bit_for(self, name: String) raises -> Int:
        for cap in self.caps:
            if cap.name == name:
                return cap.bit
        raise Error("unknown capability '" + name + "'")

    def mask_for(self, names: List[String]) raises -> Int:
        var mask = 0
        for name in names:
            mask |= self.bit_for(name)
        return mask
