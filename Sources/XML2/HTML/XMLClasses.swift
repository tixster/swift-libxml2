import CLibXML2

func isHTMLSpace(_ byte: UInt8) -> Bool {
    switch byte {
    case 9, 10, 12, 13, 32: true
    default: false
    }
}

extension String {
    var htmlTokens: [String] {
        utf8.split(whereSeparator: isHTMLSpace).map { String(decoding: $0, as: UTF8.self) }
    }
}

extension XMLElement {
    /// The unqualified id attribute.
    public var id: String? { self[attribute: "id"] }

    /// Class tokens in source order, split on HTML whitespace.
    public var classes: [String] { self[attribute: "class"]?.htmlTokens ?? [] }

    /// Tests for an attribute, including one with an empty value.
    ///
    /// - Parameters:
    ///   - name: The local attribute name.
    ///   - uri: The namespace URI, or nil for unqualified attributes.
    public func hasAttribute(_ name: String, namespaceURI uri: String? = nil) -> Bool {
        if let uri { return self[attribute: name, namespaceURI: uri] != nil }
        return self[attribute: name] != nil
    }

    /// Removes an explicit attribute. Returns false when no such attribute exists.
    ///
    /// - Parameters:
    ///   - name: The local attribute name.
    ///   - uri: The namespace URI, or nil for unqualified attributes.
    @discardableResult
    public func removeAttribute(_ name: String, namespaceURI uri: String? = nil) throws(XMLError) -> Bool {
        try validateName(name)
        if let uri, uri.isEmpty || uri.utf8.contains(0) { throw .invalidNamespace(uri) }
        defer { withExtendedLifetime(tree) {} }
        var current = pointer.pointee.properties
        while let attr = current {
            let binding = attr.pointee.ns?.pointee.href.map { String(cString: $0) }
            if String(cString: attr.pointee.name).utf8.elementsEqual(name.utf8),
                binding?.utf8.elementsEqual((uri ?? "").utf8) ?? (uri == nil)
            {
                guard xmlRemoveProp(attr) == 0 else { throw .invalidTreeOperation }
                return true
            }
            current = attr.pointee.next
        }
        return false
    }

    /// Adds a single class if missing.
    ///
    /// - Parameter token: A nonempty class without HTML whitespace.
    public func addClass(_ token: String) throws(XMLError) {
        try updateClass(token, present: true)
    }

    /// Removes all occurrences of a class.
    ///
    /// - Parameter token: A nonempty class without HTML whitespace.
    public func removeClass(_ token: String) throws(XMLError) {
        try updateClass(token, present: false)
    }

    /// Toggles one class and returns its new presence.
    ///
    /// - Parameter token: A nonempty class without HTML whitespace.
    @discardableResult
    public func toggleClass(_ token: String) throws(XMLError) -> Bool {
        let present = !hasClass(token)
        try updateClass(token, present: present)
        return present
    }

    private func updateClass(_ token: String, present: Bool) throws(XMLError) {
        guard !token.isEmpty, !token.utf8.contains(where: isHTMLSpace) else { throw .invalidContent }
        try validateContent(token)
        guard hasClass(token) != present else { return }
        var tokens = classes
        if present { tokens.append(token) } else { tokens.removeAll { $0.utf8.elementsEqual(token.utf8) } }
        if tokens.isEmpty {
            try removeAttribute("class")
        } else {
            try setAttribute("class", value: tokens.joined(separator: " "))
        }
    }
}
