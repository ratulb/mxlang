from mxtree import XMLform
from .common import DOC_PROGRAM, NONE, x_attr
from .frames import Frame


struct FramePatch(Copyable, Movable):
    var doc: Int
    var block_id: Int
    var owner_id: Int
    var cursor: Int
    var node_name: String
    var target: String

    def __init__(out self, doc: Int, block_id: Int, owner_id: Int, cursor: Int):
        self.doc = doc
        self.block_id = block_id
        self.owner_id = owner_id
        self.cursor = cursor
        self.node_name = String("")
        self.target = String("")


def stable_key(node: XMLform) raises -> String:
    if node.hasAttribute("id"):
        return "id:" + x_attr(node, "id", "")
    return "fp:" + node.toString()


def collect_nodes_in_order(node: XMLform, mut out: List[XMLform]) raises:
    var pending = List[XMLform]()
    pending.append(node.copy())
    while len(pending) > 0:
        var cur = pending.pop()
        out.append(cur.copy())
        var children = List[XMLform]()
        for child in cur.children():
            children.append(child.copy())
        var i = len(children) - 1
        while i >= 0:
            pending.append(children[i].copy())
            i -= 1


def nodes_in_order(node: XMLform) raises -> List[XMLform]:
    var out = List[XMLform]()
    collect_nodes_in_order(node, out)
    return out^


def remap_node_ids(
    old_tree: XMLform,
    new_tree: XMLform,
    old_keys: Dict[Int, String],
    new_keys: Dict[Int, String],
) raises -> Dict[Int, Int]:
    var old_groups = Dict[String, List[Int]]()
    var new_groups = Dict[String, List[Int]]()
    for node in nodes_in_order(old_tree):
        var key = old_keys[node.nodeId()]
        if key not in old_groups:
            old_groups[key] = List[Int]()
        old_groups[key].append(node.nodeId())
    for node in nodes_in_order(new_tree):
        var key = new_keys[node.nodeId()]
        if key not in new_groups:
            new_groups[key] = List[Int]()
        new_groups[key].append(node.nodeId())
    var out = Dict[Int, Int]()
    for key in old_groups.keys():
        if key not in new_groups:
            continue
        ref before = old_groups[key]
        ref after = new_groups[key]
        var count = len(before)
        if len(after) < count:
            count = len(after)
        for i in range(count):
            out[before[i]] = after[i]
    return out^


def remap_frame_id(
    old_tree: XMLform,
    new_tree: XMLform,
    remap: Dict[Int, Int],
    old_id: Int,
) raises -> Int:
    if old_id == NONE:
        return NONE
    if old_id in remap:
        return remap[old_id]
    return resolve_address(new_tree, node_address(old_tree, old_id))


def patch_graph_frame(
    old_tree: XMLform,
    new_tree: XMLform,
    nodes: Dict[String, XMLform],
    remap: Dict[Int, Int],
    fr: Frame,
) raises -> FramePatch:
    if fr.node_name not in nodes:
        raise Error("state: node '" + fr.node_name + "' missing after edit")
    if fr.target.byte_length() > 0 and fr.target not in nodes:
        raise Error("state: node '" + fr.target + "' missing after edit")
    var node = nodes[fr.node_name].copy()
    var patch = FramePatch(DOC_PROGRAM, node.nodeId(), node.nodeId(), NONE)
    if fr.cursor != NONE:
        var cursor = remap_frame_id(old_tree, new_tree, remap, fr.cursor)
        if not contains_node(new_tree, node.nodeId(), cursor):
            raise Error("state: frame cursor left its node after edit")
        patch.cursor = cursor
    patch.node_name = fr.node_name.copy()
    patch.target = fr.target.copy()
    return patch^


def patch_block_frame(
    old_tree: XMLform,
    new_tree: XMLform,
    remap: Dict[Int, Int],
    fr: Frame,
) raises -> FramePatch:
    var patch = FramePatch(
        DOC_PROGRAM,
        remap_frame_id(old_tree, new_tree, remap, fr.block_id),
        remap_frame_id(old_tree, new_tree, remap, fr.owner_id),
        remap_frame_id(old_tree, new_tree, remap, fr.cursor),
    )
    return patch^


def plan_frame_patches(
    old_tree: XMLform,
    new_tree: XMLform,
    nodes: Dict[String, XMLform],
    old_keys: Dict[Int, String],
    new_keys: Dict[Int, String],
    stack: List[Frame],
) raises -> List[FramePatch]:
    var remap = remap_node_ids(old_tree, new_tree, old_keys, new_keys)
    var patches = List[FramePatch]()
    for fr in stack:
        if fr.doc != DOC_PROGRAM:
            patches.append(FramePatch(fr.doc, fr.block_id, fr.owner_id, fr.cursor))
            continue
        if fr.node_name.byte_length() > 0:
            patches.append(patch_graph_frame(old_tree, new_tree, nodes, remap, fr))
            continue
        patches.append(patch_block_frame(old_tree, new_tree, remap, fr))
    return patches^


def collect_nodes(node: XMLform, mut out: List[XMLform]) raises:
    var pending = List[XMLform]()
    pending.append(node.copy())
    while len(pending) > 0:
        var cur = pending.pop()
        out.append(cur.copy())
        for c in cur.children():
            pending.append(c.copy())


def contains_node(root: XMLform, parent_id: Int, child_id: Int) raises -> Bool:
    var pending = List[Int]()
    pending.append(parent_id)
    while len(pending) > 0:
        var current = pending.pop()
        if current == child_id:
            return True
        var node = root.nodeById(current)
        for c in node.children():
            pending.append(c.nodeId())
    return False


def node_address(root: XMLform, id: Int) raises -> String:
    var node = root.nodeById(id)
    if node.hasAttribute("id"):
        return "id:" + x_attr(node, "id", "")
    var parts = List[String]()
    var cur = node.copy()
    while True:
        var p = cur.parent()
        if not p:
            break
        var parent = p.value()
        var idx = 0
        var found = -1
        for c in parent.children():
            idx += 1
            if c.nodeId() == cur.nodeId():
                found = idx
                break
        if found < 0:
            raise Error("state: frame address unresolved")
        parts.append(String(found))
        cur = parent
    var out = String("p:")
    var i = len(parts) - 1
    while i >= 0:
        out += parts[i]
        if i > 0:
            out += "/"
        i -= 1
    return out^


def resolve_address(root: XMLform, address: String) raises -> Int:
    if address == "p:":
        return root.nodeId()
    if address.byte_length() < 2:
        raise Error("state: bad frame address")
    if address.as_bytes()[0] == 105:
        var key = String(address.removeprefix("id:"))
        var nodes = List[XMLform]()
        collect_nodes(root, nodes)
        for candidate in nodes:
            if candidate.hasAttribute("id") and x_attr(candidate, "id", "") == key:
                return candidate.nodeId()
        raise Error("state: frame id not found after edit")
    var key = String(address.removeprefix("p:"))
    var cur = root.copy()
    for part in key.split("/"):
        var target = atol(String(part))
        var count = 0
        var found = Optional[XMLform]()
        for c in cur.children():
            count += 1
            if count == target:
                found = c.copy()
                break
        if not found:
            raise Error("state: frame path not found after edit")
        cur = found.value().copy()
    return cur.nodeId()
