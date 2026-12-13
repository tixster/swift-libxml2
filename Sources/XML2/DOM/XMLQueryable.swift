/// A document or element that can serve as the origin of a tree or XPath query.
public protocol XMLQueryable: ~Copyable {
    /// Elements in document order below the origin, including the root for a document.
    var descendantElements: XMLElementSequence { get }

    /// Evaluates an expression using the supplied prefix bindings.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate.
    ///   - namespaces: Prefix-to-URI bindings used by the expression.
    func xpath(_ source: String, namespaces: [String: String]) throws(XMLError) -> XPathResult
}

extension XMLDocument: XMLQueryable {}
extension XMLElement: XMLQueryable {}

extension XMLQueryable where Self: ~Copyable {
    /// Finds the first descendant by local name and exact namespace URI.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The exact namespace URI, or nil for an unqualified name.
    public func firstDescendant(named name: String, namespaceURI uri: String? = nil) -> XMLElement? {
        descendantElements.first(named: name, namespaceURI: uri)
    }

    /// Collects matching descendants in document order. A nil URI selects unqualified names.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - uri: The exact namespace URI, or nil for an unqualified name.
    public func descendants(named name: String, namespaceURI uri: String? = nil) -> [XMLElement] {
        Array(descendantElements.named(name, namespaceURI: uri))
    }

    /// Returns the first element in the resulting node set, skipping non-element items.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate.
    ///   - namespaces: Prefix-to-URI bindings used by the expression.
    public func firstElement(
        matching source: String,
        namespaces: [String: String] = [:]
    ) throws(XMLError) -> XMLElement? {
        guard case let .nodes(nodes) = try xpath(source, namespaces: namespaces) else { throw .expectedNodeSet }
        return nodes.lazy.compactMap(\.element).first
    }

    /// Requires a string result. Use string() in the expression to convert a node set.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate.
    ///   - namespaces: Prefix-to-URI bindings used by the expression.
    public func xpathString(_ source: String, namespaces: [String: String] = [:]) throws(XMLError) -> String {
        guard case let .string(value) = try xpath(source, namespaces: namespaces) else { throw .expectedXPathString }
        return value
    }

    /// Requires a numeric result with no implicit conversion.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate.
    ///   - namespaces: Prefix-to-URI bindings used by the expression.
    public func xpathNumber(_ source: String, namespaces: [String: String] = [:]) throws(XMLError) -> Double {
        guard case let .number(value) = try xpath(source, namespaces: namespaces) else { throw .expectedXPathNumber }
        return value
    }

    /// Requires a Boolean result with no implicit conversion.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate.
    ///   - namespaces: Prefix-to-URI bindings used by the expression.
    public func xpathBool(_ source: String, namespaces: [String: String] = [:]) throws(XMLError) -> Bool {
        guard case let .boolean(value) = try xpath(source, namespaces: namespaces) else { throw .expectedXPathBoolean }
        return value
    }
}
