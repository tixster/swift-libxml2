import CLibXML2

extension XMLElement {
    /// Full descendant text with leading and trailing Unicode whitespace removed.
    public var trimmedText: String {
        let value = text
        guard let first = value.firstIndex(where: { !$0.isWhitespace }),
            let last = value.lastIndex(where: { !$0.isWhitespace })
        else { return "" }
        return String(value[first...last])
    }

    /// Full descendant text with runs of whitespace collapsed to single spaces.
    public var normalizedText: String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether there are no child nodes, including comments and whitespace.
    public var isEmpty: Bool { childNodeSequence.isEmpty }

    /// Whether the element contains non-whitespace text at any depth.
    public var hasText: Bool { text.contains { !$0.isWhitespace } }

    /// The next sibling element, skipping intervening text and comments.
    public var nextElementSibling: XMLElement? {
        xmlNextElementSibling(pointer).map { XMLElement(tree: tree, pointer: $0) }
    }

    /// The preceding sibling element, skipping intervening text and comments.
    public var previousElementSibling: XMLElement? {
        xmlPreviousElementSibling(pointer).map { XMLElement(tree: tree, pointer: $0) }
    }

    /// The first immediate element child.
    public var firstElementChild: XMLElement? { childElements.first }

    /// The last immediate element child.
    public var lastElementChild: XMLElement? {
        xmlLastElementChild(pointer).map { XMLElement(tree: tree, pointer: $0) }
    }

    /// Parent elements ordered from the immediate parent to the root.
    public var ancestors: [XMLElement] {
        var result: [XMLElement] = []
        var current = parent
        while let ancestor = current {
            result.append(ancestor)
            current = ancestor.parent
        }
        return result
    }

    /// Other elements sharing the same parent, in document order.
    public var siblings: [XMLElement] {
        parent?.childElements.filter { $0.node != node } ?? []
    }

    /// Finds the nearest match starting with this element and continuing up the tree.
    ///
    /// - Parameters:
    ///   - name: The local name.
    ///   - uri: The exact namespace URI, or nil for unqualified elements.
    public func closest(named name: String, namespaceURI uri: String? = nil) -> XMLElement? {
        var current: XMLElement? = self
        while let element = current {
            if element.matches(name, namespaceURI: uri) { return element }
            current = element.parent
        }
        return nil
    }
}

extension Sequence where Element == XMLElement {
    /// The full text of each element, in sequence order.
    public var texts: [String] { map(\.text) }

    /// Collects attribute values, skipping missing attributes and preserving empty values.
    ///
    /// - Parameters:
    ///   - name: The local attribute name.
    ///   - uri: The namespace URI, or nil for unqualified attributes.
    public func attributeValues(_ name: String, namespaceURI uri: String? = nil) -> [String] {
        if let uri { return compactMap { $0[attribute: name, namespaceURI: uri] } }
        return compactMap { $0[attribute: name] }
    }
}

extension XMLNode {
    /// Whether this is a text or CDATA node containing only XML whitespace.
    public var isBlank: Bool {
        withExtendedLifetime(tree) { xmlIsBlankNode(pointer) == 1 }
    }
}

extension XMLElement {
    /// The nearest xml:lang value, including an explicit empty reset.
    public var language: String? {
        withExtendedLifetime(tree) { OwnedXMLString(xmlNodeGetLang(pointer))?.string }
    }

    /// True for xml:space="preserve", false for "default", nil when unspecified.
    public var preservesWhitespace: Bool? {
        withExtendedLifetime(tree) {
            switch xmlNodeGetSpacePreserve(pointer) {
            case 1: true
            case 0: false
            default: nil
            }
        }
    }

    /// The number of immediate element children, excluding other node kinds.
    public var childElementCount: Int {
        withExtendedLifetime(tree) { Int(xmlChildElementCount(pointer)) }
    }
}
