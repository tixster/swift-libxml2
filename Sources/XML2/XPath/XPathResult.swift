import CLibXML2

/// Attribute and namespace items are snapshots. Ordinary nodes retain the live DOM.
public enum XPathNode: Equatable {
    /// The document node above the root element.
    case document
    /// A live node in the original document.
    case node(XMLNode)
    /// An owned snapshot of the matched attribute.
    case attribute(XMLAttribute)
    /// An owned snapshot of a namespace binding.
    case namespace(XMLNamespace)

    /// The element handle when this item represents an element.
    public var element: XMLElement? {
        guard case let .node(node) = self else { return nil }
        return node.element
    }
}

/// A typed XPath 1.0 result without implicit scalar conversion.
public enum XPathResult: Equatable {
    /// A collection of XPath items, which may be empty.
    case nodes([XPathNode])
    /// An owned XPath string value.
    case string(String)
    /// An XPath double-precision numeric value.
    case number(Double)
    /// An XPath truth value.
    case boolean(Bool)

    /// Filter a node set without implicitly converting scalar results.
    public func elements() throws(XMLError) -> [XMLElement] {
        guard case let .nodes(nodes) = self else { throw .expectedNodeSet }
        return nodes.compactMap(\.element)
    }

    init(_ object: xmlXPathObjectPtr, tree: XMLDocument.Tree, source: String) throws(XMLError) {
        switch object.pointee.type {
        case XPATH_STRING:
            self = .string(object.pointee.stringval.map { String(cString: $0) } ?? "")
        case XPATH_NUMBER: self = .number(object.pointee.floatval)
        case XPATH_BOOLEAN: self = .boolean(object.pointee.boolval != 0)
        case XPATH_NODESET:
            guard let set = object.pointee.nodesetval?.pointee, set.nodeNr > 0, let table = set.nodeTab else {
                self = .nodes([])
                return
            }
            // The object owns both this table and the transient namespace nodes.
            let nodes = unsafe Span<xmlNodePtr?>(_unsafeStart: table, count: Int(set.nodeNr))
            var items: [XPathNode] = []
            items.reserveCapacity(nodes.count)
            for index in nodes.indices {
                guard let node = nodes[index] else { continue }
                switch node.pointee.type {
                case XML_DOCUMENT_NODE, XML_HTML_DOCUMENT_NODE:
                    items.append(.document)
                case XML_ATTRIBUTE_NODE:
                    guard let attribute = swiftXMLXPathAttribute(node) else { throw .invalidXPath(source) }
                    items.append(.attribute(XMLAttribute(snapshot: attribute)))
                case XML_NAMESPACE_DECL:
                    guard let ns = swiftXMLXPathNamespace(node) else { throw .invalidXPath(source) }
                    let prefix = ns.pointee.prefix.map { String(cString: $0) }
                    let uri = ns.pointee.href.map { String(cString: $0) } ?? ""
                    items.append(.namespace(XMLNamespace(prefix: prefix, uri: uri)))
                default:
                    items.append(.node(XMLNode(tree: tree, pointer: node)))
                }
            }
            self = .nodes(items)
        default:
            throw .invalidXPath(source)
        }
    }
}
