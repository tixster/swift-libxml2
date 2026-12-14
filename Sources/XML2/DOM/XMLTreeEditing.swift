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
        tree.retainDetached(pointer)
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
        tree.retainDetached(pointer)
    }

    private func clone(in target: XMLDocument.Tree, under destination: XMLElement?) throws(XMLError) -> xmlNodePtr {
        guard isContent else { throw .invalidTreeOperation }
        if tree !== target && containsEntityReference {
            throw .crossDocumentEntityReference
        }
        guard let copy = xmlDocCopyNode(pointer, target.pointer, 1) else { throw .allocationFailed }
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
        var declared = Set(target.namespaceDeclarations.map(\.prefix))
        var ancestor = element.parent
        while let current = ancestor {
            for ns in current.namespaceDeclarations where declared.insert(ns.prefix).inserted {
                guard xmlNewNs(root, ns.uri, ns.prefix) != nil else { throw .allocationFailed }
            }
            ancestor = current.parent
        }
        if !declared.contains(nil), let destination,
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
                tree.retainDetached(child.pointer)
                guard xmlAddPrevSibling(pointer, child.pointer) != nil else { throw .allocationFailed }
                tree.didAttach(child.pointer)
            }
        }
        try remove()
    }
}
