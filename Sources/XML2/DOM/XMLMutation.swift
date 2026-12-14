import CLibXML2

extension XMLDocument.Tree {
    func makeElement(_ name: String, namespace: XMLNamespace?, parent: xmlNodePtr?) throws(XMLError) -> xmlNodePtr {
        try validateName(name)
        guard let node = xmlNewDocNode(pointer, nil, name, nil) else { throw .allocationFailed }
        do {
            if let namespace {
                xmlSetNs(node, try namespace.resolve(on: node, scope: parent, allowShadowing: true))
            } else if let parent, let binding = xmlSearchNs(pointer, parent, nil),
                let href = binding.pointee.href, href.pointee != 0
            {
                xmlSetNs(node, binding)
            }
            return node
        } catch {
            xmlFreeNode(node)
            throw error
        }
    }
}

extension XMLElement {
    /// Omit the namespace to inherit the in-scope default namespace.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - namespace: The namespace binding for the new name.
    @discardableResult
    public func appendElement(_ name: String, namespace: XMLNamespace? = nil) throws(XMLError) -> XMLElement {
        let child = try tree.makeElement(name, namespace: namespace, parent: pointer)
        let added = try append(child)
        return XMLElement(tree: tree, pointer: added.pointer)
    }

    /// Appends a complete element with literal text and unqualified attributes.
    /// Invalid content leaves the parent unchanged.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - text: Literal text to escape when writing the element.
    ///   - attributes: Unqualified attribute names and literal values.
    ///   - namespace: The namespace binding for this element.
    @discardableResult
    public func appendElement(
        _ name: String,
        text: String,
        attributes: [String: String] = [:],
        namespace: XMLNamespace? = nil
    ) throws(XMLError) -> XMLElement {
        try insertElement(name, text: text, attributes: attributes, namespace: namespace, prepend: false)
    }

    /// Inserts a new element before all existing content, including text.
    ///
    /// - Parameters:
    ///   - name: The local element name.
    ///   - text: Optional literal text.
    ///   - attributes: Unqualified attributes.
    ///   - namespace: The namespace binding, or nil to inherit the default.
    @discardableResult
    public func prependElement(
        _ name: String,
        text: String? = nil,
        attributes: [String: String] = [:],
        namespace: XMLNamespace? = nil
    ) throws(XMLError) -> XMLElement {
        try insertElement(name, text: text, attributes: attributes, namespace: namespace, prepend: true)
    }

    private func insertElement(
        _ name: String,
        text: String?,
        attributes: [String: String],
        namespace: XMLNamespace?,
        prepend: Bool
    ) throws(XMLError) -> XMLElement {
        if let text { try validateContent(text) }
        let child = try tree.makeElement(name, namespace: namespace, parent: pointer)
        let element = XMLElement(tree: tree, pointer: child)
        do throws(XMLError) {
            for (key, value) in attributes.sorted(by: { $0.key < $1.key }) {
                try element.setAttribute(key, value: value)
            }
            if let text {
                guard let content = xmlNewDocText(tree.pointer, text) else { throw XMLError.allocationFailed }
                guard xmlAddChild(child, content) != nil else {
                    xmlFreeNode(content)
                    throw XMLError.allocationFailed
                }
            }
        } catch {
            xmlFreeNode(child)
            throw error
        }
        if prepend, let first = pointer.pointee.children {
            guard xmlAddPrevSibling(first, child) != nil else {
                xmlFreeNode(child)
                throw .allocationFailed
            }
            tree.didAttach(child)
        } else {
            _ = try append(child)
        }
        return element
    }

    /// Configures a live child. Edits made before a thrown error remain in the tree.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - namespace: The namespace binding for this element.
    ///   - configure: A synchronous operation on the newly attached child.
    @discardableResult
    public func appendElement(
        _ name: String,
        namespace: XMLNamespace? = nil,
        _ configure: (XMLElement) throws -> Void
    ) throws -> XMLElement {
        let child = try appendElement(name, namespace: namespace)
        try configure(child)
        return child
    }

    /// Adjacent text is coalesced. The returned handle refers to the resulting node.
    ///
    /// - Parameters:
    ///   - text: The literal content without markup delimiters.
    @discardableResult
    public func appendText(_ text: String) throws(XMLError) -> XMLNode {
        try node.appendLiteralText(text)
    }

    /// Appends literal character data and returns the created CDATA node.
    ///
    /// - Parameters:
    ///   - text: The literal content without markup delimiters.
    @discardableResult
    public func appendCDATA(_ text: String) throws(XMLError) -> XMLNode {
        try validateContent(text)
        guard !containsXMLDelimiter(text, "]]>") else { throw .invalidContent }
        return try append(xmlNewCDataBlock(tree.pointer, text, Int32(text.utf8.count)))
    }

    /// Appends a comment and returns its node.
    ///
    /// - Parameters:
    ///   - text: The literal content without markup delimiters.
    @discardableResult
    public func appendComment(_ text: String) throws(XMLError) -> XMLNode {
        try validateContent(text)
        guard !containsXMLDelimiter(text, "--"), text.utf8.last != 45 else { throw .invalidContent }
        return try append(xmlNewDocComment(tree.pointer, text))
    }

    /// Set a literal value. Namespaced attributes require an explicit prefix.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - value: The literal value to write.
    ///   - namespace: The namespace binding for the new name.
    public func setAttribute(_ name: String, value: String, namespace: XMLNamespace? = nil) throws(XMLError) {
        defer { withExtendedLifetime(tree) {} }
        try validateName(name)
        try validateContent(value)
        let binding: xmlNsPtr?
        if let namespace {
            guard namespace.prefix != nil else { throw .invalidNamespace(namespace.uri) }
            binding = try namespace.resolve(on: pointer, scope: pointer, allowShadowing: false)
        } else {
            guard name != "xmlns" else { throw .invalidName(name) }
            binding = nil
        }
        guard xmlSetNsProp(pointer, binding, name, value) != nil else { throw .allocationFailed }
    }

    func append(_ child: xmlNodePtr?) throws(XMLError) -> XMLNode {
        try node.appendFresh(child)
    }
}

extension XMLNode {
    func appendLiteralText(_ text: String) throws(XMLError) -> XMLNode {
        try validateContent(text)
        return try appendFresh(xmlNewDocText(tree.pointer, text))
    }

    /// Only pass fresh detached nodes. libxml2 may free a new text node when merging it.
    func appendFresh(_ child: xmlNodePtr?) throws(XMLError) -> XMLNode {
        guard let child else { throw .allocationFailed }
        guard let added = xmlAddChild(pointer, child) else {
            xmlFreeNode(child)
            throw .allocationFailed
        }
        tree.didAttach(added)
        return XMLNode(tree: tree, pointer: added)
    }
}

extension XMLElement {
    /// Appends a processing instruction after validating its target and data.
    ///
    /// - Parameters:
    ///   - target: The instruction target, excluding the reserved name xml.
    ///   - data: The instruction data without the closing delimiter.
    @discardableResult
    public func appendProcessingInstruction(_ target: String, data: String = "") throws(XMLError) -> XMLNode {
        try validateProcessingInstruction(target, data: data)
        return try append(xmlNewDocPI(tree.pointer, target, data))
    }
}
