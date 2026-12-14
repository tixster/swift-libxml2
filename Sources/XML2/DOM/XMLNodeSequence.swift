import CLibXML2

/// A repeatable view of the current tree. Each iterator stops on structural edits.
public struct XMLNodeSequence: Sequence {
    let tree: XMLDocument.Tree
    let parent: xmlNodePtr?
    let recursive: Bool

    /// The first item in the current tree view, or nil for an empty view.
    public var first: XMLNode? {
        var iterator = makeIterator()
        return iterator.next()
    }

    /// Whether this view currently contains no items.
    public var isEmpty: Bool { first == nil }

    /// Starts an independent traversal of the current tree.
    public func makeIterator() -> Iterator {
        let first: xmlNodePtr?
        if let parent {
            // Entity references and DTDs can link to declarations outside the subtree.
            let type = parent.pointee.type
            first = type == XML_ELEMENT_NODE || type == XML_DOCUMENT_FRAG_NODE ? parent.pointee.children : nil
        } else {
            first = tree.pointer.pointee.children
        }
        return Iterator(view: self, revision: tree.revision, current: first)
    }

    /// Follow child, sibling and parent links in document order without a traversal stack.
    public struct Iterator: IteratorProtocol {
        fileprivate let view: XMLNodeSequence
        fileprivate let revision: UInt
        fileprivate var current: xmlNodePtr?

        /// Advances once and returns nil at the end of the sequence.
        public mutating func next() -> XMLNode? {
            guard view.tree.revision == revision, let node = current else { return nil }
            current = successor(of: node)
            return XMLNode(tree: view.tree, pointer: node)
        }

        private func successor(of node: xmlNodePtr) -> xmlNodePtr? {
            guard view.recursive else { return node.pointee.next }
            if node.pointee.type == XML_ELEMENT_NODE, let child = node.pointee.children { return child }
            var cursor = node
            while cursor.pointee.next == nil {
                guard let ancestor = cursor.pointee.parent, ancestor != view.parent,
                    ancestor.pointee.type == XML_ELEMENT_NODE
                else { return nil }
                cursor = ancestor
            }
            return cursor.pointee.next
        }
    }
}

/// A lazy projection of a node sequence onto element nodes.
public struct XMLElementSequence: Sequence {
    let nodes: XMLNodeSequence

    /// The first item in the current tree view, or nil for an empty view.
    public var first: XMLElement? {
        var iterator = makeIterator()
        return iterator.next()
    }

    /// Whether this view currently contains no items.
    public var isEmpty: Bool { first == nil }

    /// Starts an independent traversal of the current tree.
    public func makeIterator() -> Iterator { Iterator(nodes: nodes.makeIterator()) }

    /// An independent cursor over this sequence.
    public struct Iterator: IteratorProtocol {
        fileprivate var nodes: XMLNodeSequence.Iterator
        /// Advances once and returns nil at the end of the sequence.
        public mutating func next() -> XMLElement? {
            while let node = nodes.next() {
                if let element = node.element { return element }
            }
            return nil
        }
    }
}

extension XMLDocument {
    /// Visits immediate children in order without allocating an array.
    public var childNodeSequence: XMLNodeSequence { XMLNodeSequence(tree: tree, parent: nil, recursive: false) }
    /// Visits descendants in depth-first order without following entity declarations.
    public var descendantNodes: XMLNodeSequence { XMLNodeSequence(tree: tree, parent: nil, recursive: true) }
    /// Includes the document element.
    public var descendantElements: XMLElementSequence { XMLElementSequence(nodes: descendantNodes) }
}

extension XMLNode {
    /// Visits immediate children in order without allocating an array.
    public var childNodeSequence: XMLNodeSequence { XMLNodeSequence(tree: tree, parent: pointer, recursive: false) }
    /// Visits descendants in depth-first order without following entity declarations.
    public var descendantNodes: XMLNodeSequence { XMLNodeSequence(tree: tree, parent: pointer, recursive: true) }
}

extension XMLElement {
    /// Visits immediate children in order without allocating an array.
    public var childNodeSequence: XMLNodeSequence { node.childNodeSequence }
    /// Visits immediate element children and skips mixed text.
    public var childElements: XMLElementSequence { XMLElementSequence(nodes: childNodeSequence) }
    /// Visits descendants in depth-first order without following entity declarations.
    public var descendantNodes: XMLNodeSequence { node.descendantNodes }
    /// Starts below this element and never visits its siblings.
    public var descendantElements: XMLElementSequence { XMLElementSequence(nodes: descendantNodes) }
}

extension XMLElementSequence {
    /// Returns the first match by local name. A nil URI matches only unqualified elements.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The exact namespace URI, or nil for an unqualified name.
    public func first(named name: String, namespaceURI uri: String? = nil) -> XMLElement? {
        first { $0.matches(name, namespaceURI: uri) }
    }

    /// Lazily filters by local name. A nil URI matches only unqualified elements.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The exact namespace URI, or nil for an unqualified name.
    public func named(_ name: String, namespaceURI uri: String? = nil) -> LazyFilterSequence<Self> {
        lazy.filter { $0.matches(name, namespaceURI: uri) }
    }

    /// Finds the first literal id attribute match without requiring a DTD or ID registration.
    ///
    /// - Parameters:
    ///   - id: The case-sensitive value of the unqualified id attribute.
    public func first(withID id: String) -> XMLElement? {
        first { $0[attribute: "id"]?.utf8.elementsEqual(id.utf8) == true }
    }

    /// Lazily selects elements whose class attribute contains the given token.
    ///
    /// - Parameters:
    ///   - token: A single class name without ASCII whitespace.
    public func withClass(_ token: String) -> LazyFilterSequence<Self> {
        lazy.filter { $0.hasClass(token) }
    }
}
