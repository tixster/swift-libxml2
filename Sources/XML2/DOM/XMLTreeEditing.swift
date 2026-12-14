import CLibXML2

extension XMLNode {
    /// Detach a node, preserving all handles to it and its descendants.
    /// The document root and DTD cannot be removed.
    public func remove() throws(XMLError) {
        try checkRemovable()
        guard pointer.pointee.parent != nil else { return }
        try preserveNamespaces(on: pointer, under: nil)
        detach()
    }

    /// Append an independent deep copy. The source remains in place.
    ///
    /// - Parameters:
    ///   - destination: The element that receives the subtree as its last child.
    @discardableResult
    public func copy(to destination: XMLElement) throws(XMLError) -> XMLNode {
        let copy = try clone(in: destination.tree, under: destination)
        return try destination.append(copy)
    }

    /// Append to a new parent. Use the returned handle across documents or
    /// when adjacent text merges. Earlier handles then refer to the detached original.
    ///
    /// - Parameters:
    ///   - destination: The element that receives the subtree as its last child.
    @discardableResult
    public func move(to destination: XMLElement) throws(XMLError) -> XMLNode {
        try checkRemovable()
        if tree === destination.tree {
            var ancestor: XMLElement? = destination
            while let element = ancestor {
                guard element.pointer != pointer else { throw .invalidTreeOperation }
                ancestor = element.parent
            }
            if destination.pointer.pointee.last == pointer { return self }
        }

        // xmlAddChild may free an incoming text node. Never give it a live
        // handle when merging is possible, or transfer ownership across trees.
        if tree !== destination.tree
            || (kind == .text && destination.pointer.pointee.last?.pointee.type == XML_TEXT_NODE)
        {
            let copy = try clone(in: destination.tree, under: destination)
            try prepareForRemoval(discardingOnFailure: copy)
            let result = try destination.append(copy)
            detach()
            return result
        }

        try preserveNamespaces(on: pointer, under: destination)
        detach()
        guard xmlAddChild(destination.pointer, pointer) != nil else { throw .allocationFailed }
        tree.didAttach(pointer)
        return self
    }

    /// Replace this node in place with a deep copy. Existing handles to the
    /// replaced subtree remain valid, and the source of the copy is unchanged.
    ///
    /// - Parameters:
    ///   - source: The subtree to copy into the replacement position.
    @discardableResult
    public func replace(withCopyOf source: XMLNode) throws(XMLError) -> XMLNode {
        guard pointer.pointee.parent != nil, isContent else { throw .invalidTreeOperation }
        if parent == nil {
            guard kind == .element && source.kind == .element else { throw .invalidTreeOperation }
        }
        let copy = try source.clone(in: tree, under: parent)
        try prepareForRemoval(discardingOnFailure: copy)
        guard xmlReplaceNode(pointer, copy) == pointer else {
            xmlFreeNode(copy)
            throw .invalidTreeOperation
        }
        tree.didDetach(pointer)
        return XMLNode(tree: tree, pointer: copy)
    }

    private var isContent: Bool {
        switch kind {
        case .element, .text, .cdata, .comment, .processingInstruction, .entityReference: true
        case .documentType, .other: false
        }
    }

    private func checkRemovable() throws(XMLError) {
        guard isContent, pointer != xmlDocGetRootElement(tree.pointer) else { throw .invalidTreeOperation }
    }

    private func prepareForRemoval(discardingOnFailure copy: xmlNodePtr) throws(XMLError) {
        do {
            try preserveNamespaces(on: pointer, under: nil)
        } catch {
            xmlFreeNode(copy)
            throw error
        }
    }

    private func detach() {
        xmlUnlinkNode(pointer)
        tree.didDetach(pointer)
    }

    func clone(in target: XMLDocument.Tree, under destination: XMLElement?, deep: Bool = true) throws(XMLError) -> xmlNodePtr {
        guard isContent else { throw .invalidTreeOperation }
        if tree !== target && containsEntityReference {
            throw .crossDocumentEntityReference
        }
        guard let copy = xmlDocCopyNode(pointer, target.pointer, deep ? 1 : 2) else { throw .allocationFailed }
        do {
            try preserveNamespaces(on: copy, under: destination)
            return copy
        } catch {
            xmlFreeNode(copy)
            throw error
        }
    }

    /// Entity references depend on the source DTD, including those in attributes.
    private var containsEntityReference: Bool {
        if referencesEntity { return true }
        return descendantNodes.contains { $0.referencesEntity }
    }

    private var referencesEntity: Bool {
        if kind == .entityReference { return true }
        guard let element else { return false }
        var attribute = element.pointer.pointee.properties
        while let current = attribute {
            var value = current.pointee.children
            while let part = value {
                if part.pointee.type == XML_ENTITY_REF_NODE { return true }
                value = part.pointee.next
            }
            attribute = current.pointee.next
        }
        return false
    }

    /// Pin inherited bindings before their declaring ancestors leave scope.
    /// An empty default declaration prevents an unqualified subtree from
    /// silently acquiring its new parent's namespace on serialization.
    fileprivate func preserveNamespaces(on root: xmlNodePtr, under destination: XMLElement?) throws(XMLError) {
        guard let element else { return }
        let target = XMLElement(tree: destination?.tree ?? tree, pointer: root)
        var declared = Set(target.namespaceDeclarations.map { Array(($0.prefix ?? "").utf8) })
        var ancestor = element.parent
        while let current = ancestor {
            for ns in current.namespaceDeclarations where declared.insert(Array((ns.prefix ?? "").utf8)).inserted {
                guard xmlNewNs(root, ns.uri, ns.prefix) != nil else { throw .allocationFailed }
            }
            ancestor = current.parent
        }
        if !declared.contains([]), let destination,
            let binding = xmlSearchNs(destination.tree.pointer, destination.pointer, nil),
            let href = binding.pointee.href, href.pointee != 0
        {
            guard xmlNewNs(root, "", nil) != nil else { throw .allocationFailed }
        }
    }
}

extension XMLElement {
    /// Detaches this element, retaining its subtree. The document root cannot be removed.
    public func remove() throws(XMLError) { try node.remove() }

    /// Detaches all child nodes. Existing handles remain usable.
    public func removeChildren() throws(XMLError) {
        for child in childNodes { try child.remove() }
    }

    /// Replaces the full contents with literal text, retaining detached handles.
    ///
    /// - Parameter text: The replacement text. An empty string leaves no children.
    public func setText(_ text: String) throws(XMLError) {
        try validateContent(text)
        try removeChildren()
        if !text.isEmpty { try appendText(text) }
    }

    /// Replaces this wrapper with its children in document order. The root cannot be unwrapped.
    /// Text is copied because libxml2 can merge and free an inserted text node.
    public func unwrap() throws(XMLError) {
        guard let parent else { throw .invalidTreeOperation }
        let contents = childNodes
        for child in contents {
            try child.preserveNamespaces(on: child.pointer, under: parent)
        }
        for child in contents {
            if child.kind == .text {
                guard let copy = xmlDocCopyNode(child.pointer, tree.pointer, 1) else { throw .allocationFailed }
                guard xmlAddPrevSibling(pointer, copy) != nil else {
                    xmlFreeNode(copy)
                    throw .allocationFailed
                }
                try child.remove()
            } else {
                xmlUnlinkNode(child.pointer)
                tree.didDetach(child.pointer)
                guard xmlAddPrevSibling(pointer, child.pointer) != nil else { throw .allocationFailed }
                tree.didAttach(child.pointer)
            }
        }
        try remove()
    }
}

extension XMLNode {
    /// A detached copy owned by the same document. A shallow element keeps its attributes and namespaces.
    ///
    /// - Parameters:
    ///   - deep: Whether to include child nodes.
    public func clone(deep: Bool = true) throws(XMLError) -> XMLNode {
        let copy = try clone(in: tree, under: nil, deep: deep)
        tree.registerDetached(copy)
        return XMLNode(tree: tree, pointer: copy)
    }

    /// Inserts a deep copy immediately before this node, leaving the source unchanged.
    ///
    /// - Parameters:
    ///   - source: The source to copy. Text that would merge into itself is rejected.
    @discardableResult
    public func insertBefore(_ source: XMLNode) throws(XMLError) -> XMLNode {
        try insertSibling(source, before: true)
    }

    /// Inserts a deep copy immediately after this node, leaving the source unchanged.
    ///
    /// - Parameters:
    ///   - source: The source to copy. Text that would merge into itself is rejected.
    @discardableResult
    public func insertAfter(_ source: XMLNode) throws(XMLError) -> XMLNode {
        try insertSibling(source, before: false)
    }

    private func insertSibling(_ source: XMLNode, before: Bool) throws(XMLError) -> XMLNode {
        guard let parent else { throw .invalidTreeOperation }
        // Coalescing into the source would mutate the node we promised to copy.
        if source.kind == .text, source == self || source == (before ? previousSibling : nextSibling) {
            throw .invalidTreeOperation
        }
        let copy = try source.clone(in: tree, under: parent)
        // libxml2 may merge incoming text into an existing sibling.
        guard let result = before ? xmlAddPrevSibling(pointer, copy) : xmlAddNextSibling(pointer, copy) else {
            xmlFreeNode(copy)
            throw .allocationFailed
        }
        tree.didAttach(result)
        return XMLNode(tree: tree, pointer: result)
    }

    /// The current path reported by libxml2, when available.
    public var path: String? {
        withExtendedLifetime(tree) { OwnedXMLString(xmlGetNodePath(pointer))?.string }
    }

    /// The source line reported by libxml2, when available.
    public var lineNumber: Int? {
        let line = withExtendedLifetime(tree) { xmlGetLineNo(pointer) }
        return line > 0 ? Int(line) : nil
    }
}

extension XMLElement {
    /// A detached copy in the same document. Pass false to omit child nodes.
    ///
    /// - Parameters:
    ///   - deep: Whether to include child nodes.
    public func clone(deep: Bool = true) throws(XMLError) -> XMLElement {
        let copy = try node.clone(deep: deep)
        return XMLElement(tree: tree, pointer: copy.pointer)
    }

    /// Copies this subtree into a standalone XML document without the original DTD.
    public func asDocument() throws(XMLError) -> XMLDocument {
        guard let pointer = xmlNewDoc("1.0") else { throw .allocationFailed }
        let target = XMLDocument.Tree(pointer)
        let root = try node.clone(in: target, under: nil)
        xmlDocSetRootElement(pointer, root)
        return XMLDocument(tree: target, format: .xml)
    }

    /// Changes the local name while keeping the namespace binding.
    ///
    /// - Parameters:
    ///   - name: The local name without a prefix.
    public func rename(to name: String) throws(XMLError) {
        try validateName(name)
        withExtendedLifetime(tree) { xmlNodeSetName(pointer, name) }
    }

    /// Copies explicit attributes in order, replacing matching values and keeping unrelated attributes.
    /// If a binding conflicts, earlier changes remain in place.
    ///
    /// - Parameters:
    ///   - destination: The element receiving the copies.
    public func copyAttributes(to destination: XMLElement) throws(XMLError) {
        for attribute in attributes {
            try attribute.copy(to: destination)
        }
    }

    /// Inserts a deep copy of an element immediately before this node.
    ///
    /// - Parameters:
    ///   - source: The element to copy.
    @discardableResult
    public func insertBefore(_ source: XMLElement) throws(XMLError) -> XMLElement {
        let result = try node.insertBefore(source.node)
        return XMLElement(tree: tree, pointer: result.pointer)
    }

    /// Inserts a deep copy of an element immediately after this node.
    ///
    /// - Parameters:
    ///   - source: The element to copy.
    @discardableResult
    public func insertAfter(_ source: XMLElement) throws(XMLError) -> XMLElement {
        let result = try node.insertAfter(source.node)
        return XMLElement(tree: tree, pointer: result.pointer)
    }
}

extension XMLElement {
    /// Copies one explicit attribute by expanded name. Returns false if it is absent.
    ///
    /// - Parameters:
    ///   - name: The local name without a prefix.
    ///   - uri: The namespace URI to match.
    ///   - destination: The element receiving the copies.
    @discardableResult
    public func copyAttribute(_ name: String, namespaceURI uri: String? = nil, to destination: XMLElement)
        throws(XMLError) -> Bool
    {
        defer { withExtendedLifetime(tree) {} }
        guard !name.utf8.contains(0), uri?.utf8.contains(0) != true else { return false }
        var cursor = pointer.pointee.properties
        while let attribute = cursor {
            let value = attribute.pointee
            if xmlStrEqual(value.name, name) != 0, xmlStrEqual(value.ns?.pointee.href, uri) != 0 {
                try XMLAttribute(snapshot: attribute).copy(to: destination)
                return true
            }
            cursor = value.next
        }
        return false
    }

    /// Appends deep copies of all child nodes in order, including mixed content.
    ///
    /// - Parameters:
    ///   - destination: The element receiving the copies.
    public func copyChildren(to destination: XMLElement) throws(XMLError) {
        try destination.appendChildren(childNodes)
    }

    /// Appends independent copies in input order. Existing source handles remain valid.
    ///
    /// - Parameters:
    ///   - nodes: The nodes to copy in order.
    public func appendChildren(_ nodes: some Sequence<XMLNode>) throws(XMLError) {
        // Snapshot before appending, even if the destination is inside the source.
        var pending: [xmlNodePtr] = []
        defer { for copy in pending { xmlFreeNode(copy) } }
        for child in nodes.reversed() {
            pending.append(try child.clone(in: tree, under: self))
        }
        while let copy = pending.popLast() {
            _ = try append(copy)
        }
    }
}

private extension XMLAttribute {
    func copy(to destination: XMLElement) throws(XMLError) {
        let namespace = namespaceURI.map { XMLNamespace(prefix: prefix, uri: $0) }
        try destination.setAttribute(name, value: value, namespace: namespace)
    }
}

extension XMLDocument {
    /// Installs a deep copy as the document element. Handles to the old root stay valid.
    ///
    /// - Parameters:
    ///   - source: The element to copy.
    @discardableResult
    public func setRoot(_ source: XMLElement) throws(XMLError) -> XMLElement {
        if let root {
            let result = try root.node.replace(withCopyOf: source.node)
            return XMLElement(tree: tree, pointer: result.pointer)
        }
        let copy = try source.node.clone(in: tree, under: nil)
        xmlDocSetRootElement(tree.pointer, copy)
        tree.didAttach(copy)
        return XMLElement(tree: tree, pointer: copy)
    }
}

extension XMLNode {
    /// Appends the following text sibling's contents and detaches it without invalidating handles.
    ///
    /// - Parameters:
    ///   - next: The immediately following text sibling to detach.
    @discardableResult
    public func mergeText(with next: XMLNode) throws(XMLError) -> XMLNode {
        guard kind == .text, next.kind == .text, nextSibling == next else { throw .invalidTreeOperation }
        let value = next.text
        try validateContent(value)
        // xmlTextMerge frees its second argument, so only give it a fresh copy.
        guard let copy = xmlNewDocText(tree.pointer, value) else { throw .allocationFailed }
        guard xmlTextMerge(pointer, copy) != nil else {
            xmlFreeNode(copy)
            throw .invalidTreeOperation
        }
        next.detach()
        return self
    }
}

extension XMLElement {
    /// Changes the element's namespace without rebinding existing prefixes.
    /// Pass nil to remove the binding. Conflicting local declarations are rejected.
    ///
    /// - Parameters:
    ///   - namespace: The namespace binding, or nil for an unqualified name.
    public func setNamespace(_ namespace: XMLNamespace?) throws(XMLError) {
        defer { withExtendedLifetime(tree) {} }
        if let namespace, namespace.prefix != nil {
            xmlSetNs(pointer, try namespace.resolve(on: pointer, scope: pointer, allowShadowing: false))
            return
        }
        try namespace?.validate()
        let current = self.namespace(forPrefix: nil)
        if current.map({ Array($0.uri.utf8) }) == namespace.map({ Array($0.uri.utf8) }) {
            xmlSetNs(pointer, namespace == nil ? nil : xmlSearchNs(tree.pointer, pointer, nil))
            return
        }
        var previous: xmlNsPtr?
        var local = pointer.pointee.nsDef
        while let binding = local, binding.pointee.prefix != nil {
            previous = binding
            local = binding.pointee.next
        }
        if local != nil, current != nil, let namespace { throw .invalidNamespace(namespace.uri) }
        // Keep the old default in scope below this element, including an absent default.
        for child in childElements where !child.namespaceDeclarations.contains(where: { $0.prefix == nil }) {
            guard xmlNewNs(child.pointer, current?.uri ?? "", nil) != nil else { throw .allocationFailed }
        }
        if let local {
            // Replace the declaration without changing the URI seen by existing node pointers.
            guard let replacement = xmlNewNs(nil, namespace?.uri ?? "", nil) else { throw .allocationFailed }
            replacement.pointee.next = local.pointee.next
            if let previous { previous.pointee.next = replacement } else { pointer.pointee.nsDef = replacement }
            local.pointee.next = nil
            tree.retiredNamespaces.append(local)
            xmlSetNs(pointer, namespace == nil ? nil : replacement)
        } else {
            guard let binding = xmlNewNs(pointer, namespace?.uri ?? "", nil) else { throw .allocationFailed }
            xmlSetNs(pointer, namespace == nil ? nil : binding)
        }
    }
}
