from mxtree import XMLform, is_name_char, is_name_start
from .common import NONE, as_optional, x_set_text, x_text


struct PathStep(Copyable, Movable):
    var name: String
    var index: Int
    var var_name: String
    var attr: String

    def __init__(out self, name: String, index: Int, var_name: String = "", attr: String = ""):
        self.name = name
        self.index = index
        self.var_name = var_name
        self.attr = attr


struct WriteStep(Copyable, Movable):
    var name: String
    var index: Int
    var var_name: String
    var existing: Int
    var create: Bool

    def __init__(
        out self,
        name: String,
        index: Int,
        var_name: String = "",
        existing: Int = NONE,
        create: Bool = True,
    ):
        self.name = name
        self.index = index
        self.var_name = var_name
        self.existing = existing
        self.create = create


def split_tokens(s: String) raises -> List[String]:
    var out = List[String]()
    for part in s.split(" "):
        var token = String(part)
        if token.byte_length() > 0:
            out.append(token)
    return out^


def has_token(list: String, name: String) raises -> Bool:
    for token in split_tokens(list):
        if token == name:
            return True
    return False


def valid_name(s: String) -> Bool:
    if s.byte_length() == 0:
        return False
    var b = s.as_bytes()
    if not is_name_start(b[0]):
        return False
    for i in range(1, len(b)):
        if not is_name_char(b[i]):
            return False
    return True


def _positive_int(s: String) raises -> Int:
    if s.byte_length() == 0:
        raise Error("path: empty index")
    var b = s.as_bytes()
    for i in range(len(b)):
        if b[i] < 48 or b[i] > 57:
            raise Error("path: bad index '" + s + "'")
    var v = atol(s)
    if v < 1:
        raise Error("path: index must be positive")
    return v


def split_root(path: String) raises -> Tuple[String, String]:
    var roots = List[String]()
    roots.append("$in")
    roots.append("$out")
    roots.append("$msg")
    roots.append("$this")
    for root in roots:
        var name = String(root)
        if path == name:
            return name^, String("")
        var prefix = name + "/"
        if path.startswith(prefix):
            return name^, String(path[byte=prefix.byte_length() :])
    if path.startswith("$"):
        raise Error("path: bad root in '" + path + "'")
    return String("scratch"), path.copy()


def parse_path(path: String, allow_attr: Bool = True) raises -> List[PathStep]:
    var parts = List[String]()
    var depth = 0
    var start = 0
    var b = path.as_bytes()
    for i in range(len(b)):
        if b[i] == 91:
            depth += 1
        elif b[i] == 93:
            depth -= 1
            if depth < 0:
                raise Error("path: bad step in '" + path + "'")
        if b[i] == 47 and depth == 0:
            parts.append(String(path[byte=start:i]))
            start = i + 1
    parts.append(String(path[byte=start:len(b)]))
    var out = List[PathStep]()
    for part in parts:
        var step = String(part)
        if step.byte_length() == 0:
            raise Error("path: empty step in '" + path + "'")
        var attr = String("")
        var base = step
        var at_index = -1
        var depth = 0
        var sb = step.as_bytes()
        for i in range(len(sb)):
            if sb[i] == 91:
                depth += 1
            elif sb[i] == 93:
                depth -= 1
            elif sb[i] == 64 and depth == 0:
                at_index = i
        if at_index >= 0:
            if not allow_attr:
                raise Error("path: attribute selector only in final step")
            if at_index == len(sb) - 1:
                raise Error("path: bad step '" + step + "'")
            if at_index == 0:
                base = String("")
                attr = String(step[byte=1:])
            else:
                base = String(step[byte=0:at_index])
                attr = String(step[byte=at_index + 1:])
            if attr.byte_length() == 0 or not valid_name(attr):
                raise Error("path: bad attribute '" + attr + "'")
        var open_at = -1
        var s = base.as_bytes()
        for i in range(len(s)):
            if s[i] == 91:
                open_at = i
                break
        var name = base
        var index = 0
        var var_name = String("")
        if open_at != -1:
            if s[len(s) - 1] != 93 or open_at == 0:
                raise Error("path: bad step '" + step + "'")
            name = String(base[byte=0:open_at])
            var rhs = String(base[byte=open_at + 1 : len(s) - 1])
            var numeric = True
            for c in rhs.as_bytes():
                if c < 48 or c > 57:
                    numeric = False
                    break
            if numeric:
                index = _positive_int(rhs)
            else:
                _ = parse_path(rhs, False)
                var_name = rhs
        if name.byte_length() > 0 and not valid_name(name):
            raise Error("path: bad step '" + step + "'")
        if name.byte_length() == 0 and attr.byte_length() == 0:
            raise Error("path: bad step '" + step + "'")
        out.append(PathStep(name, index, var_name, attr))
    if len(out) == 0:
        raise Error("path: empty path")
    for i in range(len(out)):
        if out[i].attr.byte_length() > 0 and i != len(out) - 1:
            raise Error("path: attribute selector only in final step")
    return out^


def child_by_tag(n: XMLform, tag: String) raises -> Optional[XMLform]:
    for c in n.children():
        if String(c.tag()) == tag:
            return as_optional(c)
    return None


def first_child_id(n: XMLform) -> Int:
    return n.firstElementChildId()


def resolve_index(data: XMLform, step: PathStep) raises -> Int:
    if step.var_name.byte_length() == 0:
        return step.index
    var found = get_path(data, step.var_name)
    if not found:
        raise Error("path: undefined index '" + step.var_name + "'")
    var value = atol(x_text(found.value()))
    if value < 1:
        raise Error("path: index must be positive")
    return value




def path_has_attr(path: String) raises -> Bool:
    try:
        var steps = parse_path(path)
        if len(steps) == 0:
            return False
        return steps[len(steps) - 1].attr.byte_length() > 0
    except:
        return False


def path_attr(path: String) raises -> String:
    var parts = split_root(path)
    var rest = parts[1]
    if rest.byte_length() == 0:
        return String("")
    var steps = parse_path(rest)
    if len(steps) == 0:
        return String("")
    return steps[len(steps) - 1].attr.copy()


def get_path_steps(data: XMLform, steps: List[PathStep]) raises -> Optional[XMLform]:
    var cur = data.copy()
    for step in steps:
        if step.name.byte_length() == 0 and step.attr.byte_length() > 0:
            continue
        var index = resolve_index(data, step)
        var count = 0
        var found = Optional[XMLform]()
        for c in cur:
            if c.tag() == step.name:
                count += 1
                if index == 0 or index == count:
                    found = c.copy()
                    break
        if not found:
            return None
        cur = found.value().copy()
    return cur^


def get_path(data: XMLform, path: String) raises -> Optional[XMLform]:
    return get_path_steps(data, parse_path(path))


def plan_write_steps(
    data: XMLform, steps: List[PathStep], path: String
) raises -> List[WriteStep]:
    var plan = List[WriteStep]()
    var cur = data.copy()
    var in_new = False
    for step in steps:
        var index = resolve_index(data, step)
        if in_new:
            if index > 1:
                raise Error("path: index out of range in '" + path + "'")
            plan.append(WriteStep(step.name, index, step.var_name, NONE, True))
            continue
        var count = 0
        var chosen = NONE
        for c in cur:
            if c.tag() == step.name:
                count += 1
                if (index == 0 and chosen == NONE) or index == count:
                    chosen = c.nodeId()
        if chosen != NONE:
            plan.append(WriteStep(step.name, index, step.var_name, chosen, False))
            cur = cur.nodeById(chosen)
        elif index == 0 or index == count + 1:
            plan.append(WriteStep(step.name, index, step.var_name, NONE, True))
            in_new = True
        else:
            raise Error("path: undefined path '" + path + "'")
    return plan^


def plan_write(data: XMLform, path: String) raises -> List[WriteStep]:
    return plan_write_steps(data, parse_path(path), path)


def resolve_write_steps(data: XMLform, steps: List[PathStep], path: String) raises -> XMLform:
    var plan = plan_write_steps(data, steps, path)
    var cur = data.copy()
    for step in plan:
        if step.create:
            cur = cur.addElement(step.name)
        else:
            cur = cur.nodeById(step.existing)
    return cur^


def resolve_write(data: XMLform, path: String) raises -> XMLform:
    return resolve_write_steps(data, parse_path(path), path)


def set_path(data: XMLform, path: String, value: String) raises:
    x_set_text(resolve_write(data, path), value)


def replace_path_contents_steps(
    data: XMLform, steps: List[PathStep], path: String, source: XMLform
) raises:
    var target = resolve_write_steps(data, steps, path)
    var text = source.text()
    # A text-only source over a text-only target is an in-place update. Calling
    # `removeChildren()` first would clear the text and force `setText()` to
    # allocate a fresh text node on every write, growing the arena without
    # bound for a long-lived document.
    if len(source.children()) == 0 and len(target.children()) == 0:
        _ = target.setText(text)
        return
    _ = target.removeChildren()
    for child in source.children():
        _ = target.appendChild(child.clone())
    if text.byte_length() > 0:
        _ = target.setText(text)


def replace_path_contents(data: XMLform, path: String, source: XMLform) raises:
    replace_path_contents_steps(data, parse_path(path), path, source)


def replace_root_contents(data: XMLform, source: XMLform) raises -> None:
    for name in data.attributeNames():
        _ = data.removeAttribute(name)
    _ = data.removeChildren()
    for name in source.attributeNames():
        _ = data.setAttribute(name, source.getAttribute(name, ""))
    for child in source.children():
        _ = data.appendChild(child.clone())
    var text = source.text()
    if text.byte_length() > 0:
        _ = data.setText(text)


def graft_path(data: XMLform, path: String, source: XMLform) raises:
    var target = resolve_write(data, path)
    for name in target.attributeNames():
        _ = target.removeAttribute(name)
    _ = target.removeChildren()
    for name in source.attributeNames():
        _ = target.setAttribute(name, source.getAttribute(name, ""))
    for child in source.children():
        _ = target.appendChild(child.clone())
    var text = source.text()
    if text.byte_length() > 0:
        _ = target.setText(text)
