# `mxlang::XmlTags`: expose `mxtree.XML` functional views to the language.
#
# `XML` is one statement with a pipeline of child operations:
#
#   <XML from="root" into="result">
#     <DESCENDANTS/>
#     <WHERE_TAG tag="item"/>
#     <SORT_BY_ATTR name="id"/>
#   </XML>
#
# The view lives only inside the statement, so no activation slots or scope
# values are needed for intermediate results. By default the final view is
# written as a carrier element under `into`; terminal ops (`TEXTS`, `ATTRS`,
# `TAGS`) write joined text instead. Every op is provider-owned and validated
# here; the kernel knows none of them.
from mxtree import XML, XMLform

from .activation import Activation
from .common import x_attr, x_child, x_count, x_tag
from .directive import DIRECTIVE_DONE, Directive
from .numbers import parse_int
from .op_spec import OpSpec
from .registry import Registry
from .tag_ctx import TagCtx


def _is_view_op(tag: String) -> Bool:
    return (
        tag == "CHILDREN"
        or tag == "DESCENDANTS"
        or tag == "PARENTS"
        or tag == "SELECT"
        or tag == "WHERE_TAG"
        or tag == "WHERE_ATTR"
        or tag == "WITHOUT_ATTR"
        or tag == "WHERE_TEXT"
        or tag == "REV"
        or tag == "DISTINCT"
        or tag == "TAKE"
        or tag == "SKIP"
        or tag == "SORT_BY_ATTR"
    )


def _is_terminal(tag: String) -> Bool:
    return tag == "TEXTS" or tag == "ATTRS" or tag == "TAGS"


def _apply_op(mut view: XML, op: XMLform) raises -> Optional[String]:
    var tag = x_tag(op)
    if tag == "CHILDREN":
        view = view.children()
    elif tag == "DESCENDANTS":
        view = view.descendants()
    elif tag == "PARENTS":
        view = view.parents()
    elif tag == "SELECT":
        view = view.select(x_attr(op, "path", ""))
    elif tag == "WHERE_TAG":
        view = view.where_tag(x_attr(op, "tag", ""))
    elif tag == "WHERE_ATTR":
        var name = x_attr(op, "name", "")
        if op.hasAttribute("value"):
            view = view.where_attr(name, x_attr(op, "value", ""))
        else:
            view = view.where_attr(name)
    elif tag == "WITHOUT_ATTR":
        view = view.without_attr(x_attr(op, "name", ""))
    elif tag == "WHERE_TEXT":
        view = view.where_text(x_attr(op, "value", ""))
    elif tag == "REV":
        view = view.rev()
    elif tag == "DISTINCT":
        view = view.distinct()
    elif tag == "TAKE":
        view = view.take(parse_int(x_attr(op, "n", "")))
    elif tag == "SKIP":
        view = view.skip(parse_int(x_attr(op, "n", "")))
    elif tag == "SORT_BY_ATTR":
        view = view.sort_by_attr(x_attr(op, "name", ""))
    elif tag == "TEXTS":
        return Optional[String](view.join_texts(x_attr(op, "sep", "")))
    elif tag == "ATTRS":
        var name = x_attr(op, "name", "")
        var sep = x_attr(op, "sep", "")
        return Optional[String](String(sep).join(view.attrs(name)))
    elif tag == "TAGS":
        var sep = x_attr(op, "sep", "")
        return Optional[String](String(sep).join(view.tags()))
    else:
        raise Error("static: unknown XML op <" + tag + ">")
    return Optional[String]()


def xml_validate(mut ctx: TagCtx, node: XMLform) raises:
    _ = ctx
    if x_attr(node, "from", "").byte_length() == 0:
        raise Error("static: XML missing 'from'")
    if x_attr(node, "into", "").byte_length() == 0:
        raise Error("static: XML missing 'into'")
    var terminal = False
    for i in range(x_count(node)):
        var op = x_child(node, i)
        var tag = x_tag(op)
        if terminal:
            raise Error("static: XML op after terminal <" + tag + ">")
        if _is_terminal(tag):
            terminal = True
            continue
        if not _is_view_op(tag):
            raise Error("static: unknown XML op <" + tag + ">")


def xml_exec(
    mut ctx: TagCtx, mut act: Activation, node: XMLform
) raises -> Directive:
    _ = act
    var from_path = x_attr(node, "from", "")
    var into = x_attr(node, "into", "")
    var found = ctx.read(from_path)
    if not found:
        raise Error("path: undefined path '" + from_path + "'")
    var view = XML.of(found.value())
    var text = Optional[String]()
    for i in range(x_count(node)):
        text = _apply_op(view, x_child(node, i))
    if text:
        var box = XMLform("v")
        _ = box.setText(text.value())
        ctx.write(into, box)
    else:
        ctx.write(into, view.wrap("view"))
    return Directive(DIRECTIVE_DONE)


struct XmlTags:
    @staticmethod
    def register(mut reg: Registry):
        reg.set_provider("xml", "1")
        reg.register_op(
            OpSpec("XML", "from into", "OP*", validate=xml_validate, exec=xml_exec)
        )
