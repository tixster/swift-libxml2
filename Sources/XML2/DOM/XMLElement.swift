import CLibXML2

/// A live element that retains its owning document tree.
public struct XMLElement {
    let tree: XMLDocument.Tree
    let pointer: xmlNodePtr

    /// The local name without a namespace prefix.
    public var name: String {
        withExtendedLifetime(tree) { String(cString: pointer.pointee.name) }
    }

    /// The expanded namespace URI, or nil for an unqualified name.
    public var namespaceURI: String? {
        withExtendedLifetime(tree) {
            pointer.pointee.ns?.pointee.href.map { String(cString: $0) }
        }
    }

    /// Includes text from all descendants.
    public var text: String {
        node.text
    }

    /// Concatenates immediate text and CDATA without trimming or inserting spaces.
    public var ownText: String {
        childNodeSequence.reduce(into: "") { result, child in
            switch child.kind {
            case .text, .cdata, .entityReference: result += child.text
            default: break
            }
        }
    }

    /// Matches a single case-sensitive token in the unqualified class attribute.
    ///
    /// - Parameters:
    ///   - token: A single class name without ASCII whitespace.
    public func hasClass(_ token: String) -> Bool {
        guard !token.isEmpty, let classes = self[attribute: "class"] else { return false }
        // HTML separates tokens with ASCII whitespace, including form feed.
        return classes.utf8.split { byte in
            switch byte {
            case 9, 10, 12, 13, 32: true
            default: false
            }
        }.contains { $0.elementsEqual(token.utf8) }
    }

    /// Reads an unqualified attribute, returning nil if absent.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    public subscript(attribute name: String) -> String? {
        guard !name.utf8.contains(0) else { return nil }
        return withExtendedLifetime(tree) { OwnedXMLString(xmlGetNoNsProp(pointer, name))?.string }
    }

    /// Immediate element children collected into an array.
    public var children: [XMLElement] { Array(childElements) }

    /// The first matching immediate child in document order, or nil if absent.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The namespace URI, or nil to match only unqualified elements.
    public subscript(child name: String, namespaceURI uri: String? = nil) -> XMLElement? {
        childElements.first(named: name, namespaceURI: uri)
    }

    /// Returns all matching immediate children in document order.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The namespace URI, or nil to match only unqualified elements.
    public func children(named name: String, namespaceURI uri: String? = nil) -> [XMLElement] {
        Array(childElements.named(name, namespaceURI: uri))
    }

    func matches(_ name: String, namespaceURI uri: String?) -> Bool {
        // XML names and namespace URIs compare without Unicode normalization.
        guard self.name.utf8.elementsEqual(name.utf8) else { return false }
        guard let uri else { return namespaceURI == nil }
        return namespaceURI?.utf8.elementsEqual(uri.utf8) == true
    }
}

extension XMLElement {
    /// Parses the literal attribute value, returning nil for missing or invalid values.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The exact namespace URI, or nil for an unqualified name.
    ///   - type: The Swift type used to parse the literal value.
    public func attribute<Value: LosslessStringConvertible>(
        _ name: String,
        namespaceURI uri: String? = nil,
        as type: Value.Type
    ) -> Value? {
        let value = if let uri { self[attribute: name, namespaceURI: uri] } else { self[attribute: name] }
        return value.flatMap(type.init)
    }

    /// Parses the first matching child's full text without trimming whitespace.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The exact namespace URI, or nil for an unqualified name.
    ///   - type: The Swift type used to parse the literal value.
    public func childValue<Value: LosslessStringConvertible>(
        _ name: String,
        namespaceURI uri: String? = nil,
        as type: Value.Type
    ) -> Value? {
        self[child: name, namespaceURI: uri].flatMap { type.init($0.text) }
    }
}
