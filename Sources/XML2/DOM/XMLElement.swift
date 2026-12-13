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
}
