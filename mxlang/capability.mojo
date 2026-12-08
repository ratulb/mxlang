# Canonical capability vocabulary.
#
# A capability is a name. No bit is assigned at authoring time: a registry
# collects declarations and requirements, and `freeze()` sorts the names and
# assigns dense bits deterministically. Sources, manifests, policy, tags, and
# snapshots carry names; an integer mask exists only inside a frozen table.

struct Capability(Copyable, Movable):
    var name: String

    def __init__(out self, name: String):
        self.name = name.copy()


struct CapabilitySet(Copyable, Movable, Sized):
    # An ordered, unique name set. `allow_all` is policy-only: it means every
    # capability declared in the frozen table is allowed.
    var caps: List[Capability]
    var allow_all: Bool

    def __init__(out self):
        self.caps = List[Capability]()
        self.allow_all = False

    def add(mut self, var capability: Capability) raises:
        # A duplicate inside one declaration set is a provider bug; the same
        # global name arriving from two providers is not (see Registry).
        for cap in self.caps:
            if cap.name == capability.name:
                raise Error("capability: duplicate '" + capability.name + "'")
        self.caps.append(capability^)

    def add_name(mut self, name: String) raises:
        self.add(Capability(name))

    def has(self, name: String) -> Bool:
        if self.allow_all:
            return True
        for cap in self.caps:
            if cap.name == name:
                return True
        return False

    def names(self) -> List[String]:
        var out = List[String]()
        for cap in self.caps:
            out.append(cap.name.copy())
        return out^

    def __len__(self) -> Int:
        return len(self.caps)

    def is_all(self) -> Bool:
        return self.allow_all


def all_capabilities() -> CapabilitySet:
    var caps = CapabilitySet()
    caps.allow_all = True
    return caps^


def capability_policy(spec: String) raises -> CapabilitySet:
    # Parse a policy text such as "pure,read,db-read", "none", or "all".
    var policy = CapabilitySet()
    for part in spec.split(","):
        var name = String(String(part).strip())
        if name.byte_length() == 0 or name == "none":
            continue
        if name == "all":
            policy.allow_all = True
            continue
        policy.add_name(name)
    return policy^


def intersect_capabilities(
    a: CapabilitySet, b: CapabilitySet
) raises -> CapabilitySet:
    # Least privilege: a capability survives only if both sides allow it.
    var out = CapabilitySet()
    if a.allow_all and b.allow_all:
        out.allow_all = True
        return out^
    if a.allow_all:
        return b.copy()
    if b.allow_all:
        return a.copy()
    for name in a.names():
        if b.has(name):
            out.add_name(name)
    return out^


struct FrozenCapabilities(Copyable, Movable, Sized):
    # The only place capability bits exist. `names` is sorted; `bits[i]` is the
    # dense bit assigned to `names[i]`; `allowed` is the frozen policy mask.
    var names: List[String]
    var bits: List[Int]
    var allowed: Int

    def __init__(out self):
        self.names = List[String]()
        self.bits = List[Int]()
        self.allowed = 0

    def __init__(
        out self, var names: List[String], var bits: List[Int], allowed: Int
    ):
        self.names = names^
        self.bits = bits^
        self.allowed = allowed

    def __len__(self) -> Int:
        return len(self.names)

    def has(self, name: String) -> Bool:
        for n in self.names:
            if n == name:
                return True
        return False

    def bit_for(self, name: String) raises -> Int:
        for i in range(len(self.names)):
            if self.names[i] == name:
                return self.bits[i]
        raise Error("capability: unknown '" + name + "'")

    def mask_for(self, names: List[String]) raises -> Int:
        var mask = 0
        for name in names:
            mask |= self.bit_for(name)
        return mask

    def mask_for_set(self, caps: CapabilitySet) raises -> Int:
        if caps.allow_all:
            return self.all_bits()
        return self.mask_for(caps.names())

    def all_bits(self) -> Int:
        var mask = 0
        for bit in self.bits:
            mask |= bit
        return mask

    def allows(self, required: Int) -> Bool:
        return (required & self.allowed) == required

    def allows_name(self, name: String) raises -> Bool:
        return self.allows(self.bit_for(name))

    def allows_names(self, names: List[String]) raises -> Bool:
        return self.allows(self.mask_for(names))

    def allowed_names(self) -> List[String]:
        var out = List[String]()
        for i in range(len(self.names)):
            if (self.bits[i] & self.allowed) != 0:
                out.append(self.names[i].copy())
        return out^


def _sort_names(mut names: List[String]):
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            if names[j] < names[i]:
                var tmp = names[i].copy()
                names[i] = names[j].copy()
                names[j] = tmp


def freeze_capabilities(
    declared: CapabilitySet, policy: CapabilitySet
) raises -> FrozenCapabilities:
    # Deterministic assignment: sort declared names, dense bit per position.
    # A duplicate declaration is a hard error; a policy name that was never
    # declared fails closed.
    var names = declared.names()
    _sort_names(names)
    for i in range(1, len(names)):
        if names[i] == names[i - 1]:
            raise Error("capability: duplicate '" + names[i] + "'")
    var bits = List[Int]()
    for i in range(len(names)):
        bits.append(1 << i)
    var frozen = FrozenCapabilities(names.copy(), bits.copy(), 0)
    for name in policy.names():
        if not frozen.has(name):
            raise Error("capability: unknown '" + name + "'")
    frozen.allowed = frozen.mask_for_set(policy)
    return frozen^


def standard_capabilities() raises -> CapabilitySet:
    # The standard vocabulary is declared exactly like an extension's: names
    # only. A provider that needs one of these registers it once.
    var caps = CapabilitySet()
    caps.add(Capability("pure"))
    caps.add(Capability("read"))
    caps.add(Capability("write"))
    caps.add(Capability("exec"))
    caps.add(Capability("net"))
    caps.add(Capability("ipc"))
    return caps^


def capabilities_allow(required: List[String], allowed: CapabilitySet) -> Bool:
    for name in required:
        if not allowed.has(name):
            return False
    return True


def capability_names(spec: String) -> List[String]:
    # Split a comma-separated declaration ("read,db-read") into unique names.
    var out = List[String]()
    for part in spec.split(","):
        var name = String(String(part).strip())
        if name.byte_length() == 0:
            continue
        var seen = False
        for existing in out:
            if existing == name:
                seen = True
        if not seen:
            out.append(name^)
    return out^
