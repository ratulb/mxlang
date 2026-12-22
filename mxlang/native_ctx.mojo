from std.os.path import exists, join, realpath


struct NativeCtx(Copyable, Movable):
    var root: String
    var prefix: String
    var max_read_bytes: Int
    # Egress policy carried for network natives (e.g. the <llm> bridge):
    # when egress_restricted, only endpoint names in egress may be used.
    # Policy itself is deployer data (service manifest); the driver
    # freezes the permitted set here at boot.
    var egress_restricted: Bool
    var egress: List[String]

    def __init__(out self, root: String, max_read_bytes: Int = 16 * 1024 * 1024) raises:
        self.root = realpath(root)
        self.prefix = self.root + "/"
        self.max_read_bytes = max_read_bytes
        self.egress_restricted = False
        self.egress = List[String]()

    def set_egress(mut self, restricted: Bool, names: List[String]):
        self.egress_restricted = restricted
        self.egress = names.copy()

    def _check_lexical(self, rel: String) raises:
        if rel.byte_length() == 0:
            raise Error("denied: empty path")
        if rel.startswith("/"):
            raise Error("denied: absolute path")
        for part in rel.split("/"):
            if part == "..":
                raise Error("denied: path escape")

    def _confine(self, full: String) raises -> String:
        if full != self.root and not full.startswith(self.prefix):
            raise Error(
                "denied: sandbox escape (path must stay inside '"
                + self.root
                + "')"
            )
        return String(full)

    def _absolute(self, rel: String) raises -> String:
        """Confined canonical form of an absolute path. Real logs print
        absolute paths, so they are accepted when they resolve inside
        the root; anything else names the root in the error."""
        var full = realpath(rel)
        if full != self.root and not full.startswith(self.prefix):
            raise Error(
                "denied: '"
                + rel
                + "' is outside root '"
                + self.root
                + "'"
            )
        return String(full)

    def resolve_existing(self, rel: String) raises -> String:
        if rel.startswith("/"):
            return self._absolute(rel)
        self._check_lexical(rel)
        var candidate = join(self.root, rel)
        return self._confine(realpath(candidate))

    def resolve_writable(self, rel: String) raises -> String:
        var absolute = rel.startswith("/")
        if not absolute:
            self._check_lexical(rel)
        var parts = rel.split("/")
        var child = parts[len(parts) - 1]
        if child.byte_length() == 0:
            raise Error("denied: bad path")
        var parent = String("/") if absolute else self.root
        for i in range(len(parts) - 1):
            if parts[i].byte_length() == 0:
                continue
            parent = join(parent, String(parts[i]))
        var parent_c = self._confine(realpath(parent))
        var target = join(parent_c, String(child))
        if exists(target):
            target = self._confine(realpath(target))
        return String(target)

    def exists(self, rel: String) raises -> Bool:
        if rel.startswith("/"):
            if not exists(rel):
                return False
            _ = self._absolute(rel)
            return True
        self._check_lexical(rel)
        var candidate = join(self.root, rel)
        if not exists(candidate):
            return False
        _ = self._confine(realpath(candidate))
        return True
