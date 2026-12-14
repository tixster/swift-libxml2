import CLibXML2

/// A noncopyable document handle. Elements can outlive the handle.
public struct XMLDocument: ~Copyable {
    /// The document and its elements share the lifetime of a single libxml2 tree.
    final class Tree {
        let pointer: xmlDocPtr
        var sourceURI: XMLURI?

        init(_ pointer: xmlDocPtr) {
            self.pointer = pointer
        }

        // All active traversal cursors stop before following links changed by an edit.
        private(set) var revision: UInt = 0

        // Only roots of detached subtrees belong here. Their descendants are
        // freed recursively. Keep the document dictionary alive until the end.
        private var detached: Set<xmlNodePtr> = []

        // Descendants, including detached ones, may still reference an old binding.
        var retiredNamespaces: [xmlNsPtr] = []

        func didDetach(_ node: xmlNodePtr) {
            revision &+= 1
            registerDetached(node)
        }

        func registerDetached(_ node: xmlNodePtr) {
            detached.insert(node)
        }

        func didAttach(_ node: xmlNodePtr) {
            revision &+= 1
            detached.remove(node)
        }

        deinit {
            for node in detached { xmlFreeNode(node) }
            for binding in retiredNamespaces { xmlFreeNs(binding) }
            xmlFreeDoc(pointer)
        }
    }

    /// The syntax used for parsing and serialization.
    public enum Format: Sendable {
        /// XML syntax with well-formedness checks.
        case xml
        /// HTML syntax with libxml2 recovery rules.
        case html
    }

    let tree: Tree
    /// The syntax associated with this tree.
    public let format: Format

    /// Create an XML 1.0 document with a single root element.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - namespace: The namespace binding for the new name.
    public init(root name: String, namespace: XMLNamespace? = nil) throws(XMLError) {
        _ = LibXMLRuntime.initialized
        guard let document = xmlNewDoc("1.0") else { throw .allocationFailed }
        let tree = Tree(document)
        let root = try tree.makeElement(name, namespace: namespace, parent: nil)
        xmlDocSetRootElement(document, root)
        self.tree = tree
        self.format = .xml
    }

    init(tree: Tree, format: Format) {
        self.tree = tree
        self.format = format
    }

    /// Returns a deep copy of the document, preserving its format and source URI.
    ///
    /// Edits to either tree leave the other unchanged. Detached nodes are excluded.
    public func clone() throws(XMLError) -> XMLDocument {
        guard let pointer = xmlCopyDoc(tree.pointer, 1) else { throw .allocationFailed }
        let copy = Tree(pointer)
        copy.sourceURI = tree.sourceURI
        return XMLDocument(tree: copy, format: format)
    }

    /// The document element, or nil if no element exists.
    public var root: XMLElement? {
        xmlDocGetRootElement(tree.pointer).map { XMLElement(tree: tree, pointer: $0) }
    }
}
