import CLibXML2

/// A snapshot of an explicit attribute. Namespace declarations are listed separately.
public struct XMLAttribute: Equatable, Sendable {
    /// The local name without a namespace prefix.
    public let name: String
    /// The namespace prefix, or nil for an unprefixed name.
    public let prefix: String?
    /// The expanded namespace URI, or nil for an unqualified name.
    public let namespaceURI: String?
    /// The decoded attribute value.
    public let value: String
}

/// A namespace declaration. A nil prefix denotes the default namespace.
public struct XMLNamespace: Equatable, Sendable {
    /// The namespace prefix, or nil for an unprefixed name.
    public let prefix: String?
    /// The namespace URI bound to the prefix.
    public let uri: String

    /// Creates a namespace declaration for a prefix or the default namespace.
    ///
    /// - Parameters:
    ///   - prefix: The prefix as written, or nil for no prefix.
    ///   - uri: The namespace URI bound by this declaration.
    public init(prefix: String? = nil, uri: String) {
        self.prefix = prefix
        self.uri = uri
    }
}

extension XMLElement {
    /// The namespace prefix, or nil for an unprefixed name.
    public var prefix: String? {
        withExtendedLifetime(tree) {
            pointer.pointee.ns?.pointee.prefix.map { String(cString: $0) }
        }
    }

    /// Declarations on this element, excluding inherited bindings.
    public var namespaceDeclarations: [XMLNamespace] {
        defer { withExtendedLifetime(tree) {} }
        var result: [XMLNamespace] = []
        var current = pointer.pointee.nsDef
        while let ns = current {
            let prefix = ns.pointee.prefix.map { String(cString: $0) }
            let uri = ns.pointee.href.map { String(cString: $0) } ?? ""
            result.append(XMLNamespace(prefix: prefix, uri: uri))
            current = ns.pointee.next
        }
        return result
    }

    /// Snapshots of explicit attributes, excluding namespace declarations.
    public var attributes: [XMLAttribute] {
        defer { withExtendedLifetime(tree) {} }
        var result: [XMLAttribute] = []
        var current = pointer.pointee.properties
        while let attribute = current {
            result.append(XMLAttribute(snapshot: attribute))
            current = attribute.pointee.next
        }
        return result
    }

    /// Look up a local attribute name by namespace URI, regardless of its prefix.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The namespace URI of the requested attribute.
    public subscript(attribute name: String, namespaceURI uri: String) -> String? {
        guard !uri.isEmpty, !uri.utf8.contains(0), !name.utf8.contains(0) else { return nil }
        return withExtendedLifetime(tree) { OwnedXMLString(xmlGetNsProp(pointer, name, uri))?.string }
    }
}

extension XMLAttribute {
    init(snapshot attribute: xmlAttrPtr) {
        let ns = attribute.pointee.ns
        let value = OwnedXMLString(xmlNodeListGetString(attribute.pointee.doc, attribute.pointee.children, 1))
        self.init(
            name: String(cString: attribute.pointee.name),
            prefix: ns?.pointee.prefix.map { String(cString: $0) },
            namespaceURI: ns?.pointee.href.map { String(cString: $0) },
            value: value?.string ?? ""
        )
    }
}
