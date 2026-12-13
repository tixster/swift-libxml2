import CLibXML2

/// Compile once and borrow the expression for successive evaluations.
public struct XPathExpression: ~Copyable {
    /// The original expression supplied for compilation.
    public let source: String
    fileprivate let pointer: xmlXPathCompExprPtr

    /// Compiles an XPath 1.0 expression for repeated evaluation.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate or compile.
    public init(_ source: String) throws(XMLError) {
        guard !source.utf8.contains(0) else { throw .invalidXPath(source) }
        _ = LibXMLRuntime.initialized
        guard let context = xmlXPathNewContext(nil) else { throw .allocationFailed }
        defer { xmlXPathFreeContext(context) }
        context.pointee.error = { _, _ in }
        guard let compiled = xmlXPathCtxtCompile(context, source) else { throw .invalidXPath(source) }
        self.source = source
        self.pointer = compiled
    }

    deinit { xmlXPathFreeCompExpr(pointer) }
}

/// Reusable bindings scoped to one document or element.
public struct XPathContext: ~Copyable {
    let tree: XMLDocument.Tree
    let pointer: xmlXPathContextPtr
    let functions = XPathFunctions()
    private let origin: xmlNodePtr

    init(tree: XMLDocument.Tree, origin: xmlNodePtr, namespaces: [String: String]) throws(XMLError) {
        guard let context = xmlXPathNewContext(tree.pointer) else { throw .allocationFailed }
        context.pointee.error = { _, _ in }
        for (prefix, uri) in namespaces {
            guard !prefix.isEmpty, !uri.isEmpty, !prefix.utf8.contains(0), !uri.utf8.contains(0),
                xmlValidateNCName(prefix, 0) == 0,
                xmlXPathRegisterNs(context, prefix, uri) == 0
            else {
                xmlXPathFreeContext(context)
                throw .invalidNamespace(prefix)
            }
        }
        self.tree = tree
        self.pointer = context
        self.origin = origin
    }

    deinit {
        functions.localExpression = nil
        xmlXPathFreeContext(pointer)
    }

    /// Evaluates a query using the current namespace, variable and function bindings.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate or compile.
    public func evaluate(_ source: String) throws(XMLError) -> XPathResult {
        guard !source.utf8.contains(0) else { throw .invalidXPath(source) }
        resetOrigin()
        return try read(xmlXPathEvalExpression(source, pointer), source: source)
    }

    /// Evaluates a query using the current namespace, variable and function bindings.
    ///
    /// - Parameters:
    ///   - expression: The compiled XPath expression to borrow.
    public func evaluate(_ expression: borrowing XPathExpression) throws(XMLError) -> XPathResult {
        resetOrigin()
        if !functions.handlers.isEmpty {
            if functions.localExpression?.source != expression.source {
                let local = try XPathExpression(expression.source)
                functions.localExpression = consume local
            }
            guard let code = functions.localExpression?.pointer else { throw .allocationFailed }
            return try read(xmlXPathCompiledEval(code, pointer), source: expression.source)
        }
        return try read(xmlXPathCompiledEval(expression.pointer, pointer), source: expression.source)
    }

    // Predicates may change the context node, position and size during evaluation.
    func resetOrigin() {
        functions.failure = nil
        pointer.pointee.node = origin
        pointer.pointee.contextSize = 1
        pointer.pointee.proximityPosition = 1
    }

    private func read(_ result: xmlXPathObjectPtr?, source: String) throws(XMLError) -> XPathResult {
        if let name = functions.failure {
            if let result { xmlXPathFreeObject(result) }
            throw .invalidXPathFunction(name)
        }
        guard let result else { throw .invalidXPath(source) }
        defer { xmlXPathFreeObject(result) }
        return try XPathResult(result, tree: tree, source: source)
    }
}

extension XMLDocument {
    /// Creates a reusable query context with this item as the origin.
    ///
    /// - Parameters:
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    public func xpathContext(namespaces: [String: String] = [:]) throws(XMLError) -> XPathContext {
        try XPathContext(tree: tree, origin: swiftXMLDocumentNode(tree.pointer), namespaces: namespaces)
    }

    /// Evaluates an XPath 1.0 expression relative to this context.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate or compile.
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    public func xpath(_ source: String, namespaces: [String: String] = [:]) throws(XMLError) -> XPathResult {
        try xpathContext(namespaces: namespaces).evaluate(source)
    }

    /// Returns only element nodes. Bind a prefix even for a default namespace.
    ///
    /// - Parameters:
    ///   - xpath: An XPath expression selecting a node set.
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    public func elements(matching xpath: String, namespaces: [String: String] = [:]) throws(XMLError) -> [XMLElement] {
        try self.xpath(xpath, namespaces: namespaces).elements()
    }
}

extension XMLElement {
    /// Creates a reusable query context with this item as the origin.
    ///
    /// - Parameters:
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    public func xpathContext(namespaces: [String: String] = [:]) throws(XMLError) -> XPathContext {
        try XPathContext(tree: tree, origin: pointer, namespaces: namespaces)
    }

    /// Evaluates an XPath 1.0 expression relative to this context.
    ///
    /// - Parameters:
    ///   - source: The XPath 1.0 expression to evaluate or compile.
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    public func xpath(_ source: String, namespaces: [String: String] = [:]) throws(XMLError) -> XPathResult {
        try xpathContext(namespaces: namespaces).evaluate(source)
    }

    /// Use a relative expression such as "./item" to query this subtree.
    ///
    /// - Parameters:
    ///   - xpath: An XPath expression selecting a node set.
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    public func elements(matching xpath: String, namespaces: [String: String] = [:]) throws(XMLError) -> [XMLElement] {
        try self.xpath(xpath, namespaces: namespaces).elements()
    }
}
