import CLibXML2

/// A node in document order. The document itself is represented by XMLDocument.
public struct XMLNode: Equatable {
    /// The category of a DOM node.
    public enum Kind: Sendable {
        /// An element with attributes and child nodes.
        case element
        /// Decoded character data.
        case text
        /// A CDATA section with literal character data.
        case cdata
        /// An XML comment without its delimiters.
        case comment
        /// A processing instruction with its target and data.
        case processingInstruction
        /// A reference to an entity declaration.
        case entityReference
        /// A document type declaration.
        case documentType
        /// A native node category without a dedicated Swift case.
        case other
    }

    let tree: XMLDocument.Tree
    let pointer: xmlNodePtr

    /// Tests whether both handles refer to the same node in the same tree.
    ///
    /// - Parameters:
    ///   - lhs: The first node handle.
    ///   - rhs: The second node handle.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tree === rhs.tree && lhs.pointer == rhs.pointer
    }

    /// The category of the underlying tree node.
    public var kind: Kind {
        withExtendedLifetime(tree) {
            switch pointer.pointee.type {
            case XML_ELEMENT_NODE: .element
            case XML_TEXT_NODE: .text
            case XML_CDATA_SECTION_NODE: .cdata
            case XML_COMMENT_NODE: .comment
            case XML_PI_NODE: .processingInstruction
            case XML_ENTITY_REF_NODE: .entityReference
            case XML_DTD_NODE, XML_DOCUMENT_TYPE_NODE: .documentType
            default: .other
            }
        }
    }

    /// The local element name, processing instruction target, entity or DTD name.
    public var name: String? {
        switch kind {
        case .element, .processingInstruction, .entityReference, .documentType:
            withExtendedLifetime(tree) { pointer.pointee.name.map { String(cString: $0) } }
        default: nil
        }
    }

    /// The element handle when this item represents an element.
    public var element: XMLElement? {
        kind == .element ? XMLElement(tree: tree, pointer: pointer) : nil
    }

    /// Element content includes descendant text. Comments and instructions return their own data.
    public var text: String {
        guard kind != .documentType else { return "" }
        return withExtendedLifetime(tree) { OwnedXMLString(xmlNodeGetContent(pointer))?.string ?? "" }
    }

    /// Top-level nodes have no parent element.
    public var parent: XMLElement? {
        guard let parent = pointer.pointee.parent, parent.pointee.type == XML_ELEMENT_NODE else { return nil }
        return XMLElement(tree: tree, pointer: parent)
    }

    /// The preceding node under the same parent, including text.
    public var previousSibling: XMLNode? {
        pointer.pointee.prev.map { XMLNode(tree: tree, pointer: $0) }
    }

    /// The following node under the same parent, including text.
    public var nextSibling: XMLNode? {
        pointer.pointee.next.map { XMLNode(tree: tree, pointer: $0) }
    }

    /// Entity references and DTDs are leaves. Their C links can point to declarations.
    public var childNodes: [XMLNode] { Array(childNodeSequence) }
}

extension XMLDocument {
    /// Includes top-level comments, processing instructions, DTD and the root element.
    public var childNodes: [XMLNode] { Array(childNodeSequence) }
}

extension XMLElement {
    /// A live node handle for this element.
    public var node: XMLNode { XMLNode(tree: tree, pointer: pointer) }
    /// The enclosing element, or nil at the document boundary.
    public var parent: XMLElement? { node.parent }
    /// Immediate child nodes in document order, including mixed content.
    public var childNodes: [XMLNode] { node.childNodes }
}
