import CLibXML2

/// An independent, reusable container for mixed XML content without a root element.
public struct XMLDocumentFragment: ~Copyable {
    private let container: XMLNode

    /// Creates an empty fragment with its own document lifetime.
    public init() throws(XMLError) {
        _ = LibXMLRuntime.initialized
        guard let document = xmlNewDoc("1.0") else { throw .allocationFailed }
        let tree = XMLDocument.Tree(document)
        guard let fragment = xmlNewDocFragment(document) else { throw .allocationFailed }
        tree.registerDetached(fragment)
        container = XMLNode(tree: tree, pointer: fragment)
    }

    /// The fragment's current top-level nodes in order.
    public var childNodes: [XMLNode] { container.childNodes }

    /// Appends a deep copy, preserving the original node.
    ///
    /// - Parameters:
    ///   - source: The node to copy.
    @discardableResult
    public func append(_ source: XMLNode) throws(XMLError) -> XMLNode {
        try container.appendFresh(source.clone(in: container.tree, under: nil))
    }

    /// Appends an element and returns its live handle.
    ///
    /// - Parameters:
    ///   - name: The local name without a prefix.
    ///   - namespace: The namespace binding, or nil for an unqualified name.
    @discardableResult
    public func appendElement(_ name: String, namespace: XMLNamespace? = nil) throws(XMLError) -> XMLElement {
        let element = try container.tree.makeElement(name, namespace: namespace, parent: nil)
        let result = try container.appendFresh(element)
        return XMLElement(tree: result.tree, pointer: result.pointer)
    }

    /// Appends literal text. Adjacent text may coalesce.
    ///
    /// - Parameters:
    ///   - text: The literal text to append.
    @discardableResult
    public func appendText(_ text: String) throws(XMLError) -> XMLNode {
        try container.appendLiteralText(text)
    }
}

extension XMLElement {
    /// Appends copies of the fragment's nodes, leaving it available for reuse.
    ///
    /// - Parameters:
    ///   - fragment: The reusable fragment to copy.
    public func appendChildren(_ fragment: borrowing XMLDocumentFragment) throws(XMLError) {
        try appendChildren(fragment.childNodes)
    }
}
