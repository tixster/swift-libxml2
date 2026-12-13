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

    /// Adjacent text is coalesced. The returned handle refers to the resulting node.
    ///
    /// - Parameters:
    ///   - text: The literal content without markup delimiters.
    @discardableResult
    public func appendText(_ text: String) throws(XMLError) -> XMLNode {
        try validateContent(text)
        return try append(xmlNewDocText(tree.pointer, text))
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

    /// Only pass fresh detached nodes. libxml2 may free a new text node when merging it.
    func append(_ child: xmlNodePtr?) throws(XMLError) -> XMLNode {
        guard let child else { throw .allocationFailed }
        guard let added = xmlAddChild(pointer, child) else {
            xmlFreeNode(child)
            throw .allocationFailed
        }
        tree.didAttach(added)
        return XMLNode(tree: tree, pointer: added)
    }
}
