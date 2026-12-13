import CLibXML2

/// A compiled libxml2 tree pattern, using its XPath subset.
public struct XMLPattern: ~Copyable {
    private let pointer: SwiftXMLPattern
    /// The original expression supplied for compilation.
    public let source: String

    /// Compiles a tree pattern using the supplied prefix bindings.
    ///
    /// - Parameters:
    ///   - source: An element path in the libxml2 pattern syntax.
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    public init(_ source: String, namespaces: [String: String] = [:]) throws(XMLError) {
        try XMLFeature.pattern.require()
        guard !source.isEmpty, !source.utf8.contains(0) else { throw .invalidPattern(source) }
        var pairs: [String] = []
        for (prefix, uri) in namespaces {
            guard !prefix.isEmpty, !uri.isEmpty, !prefix.utf8.contains(0), !uri.utf8.contains(0),
                xmlValidateNCName(prefix, 0) == 0
            else { throw .invalidNamespace(prefix) }
            pairs.append(uri)
            pairs.append(prefix)
        }
        var table = try XMLStringTable(pairs)
        guard let pattern = swiftXMLPattern(source, &table.entries) else { throw .invalidPattern(source) }
        self.pointer = pattern
        self.source = source
    }

    deinit { swiftXMLFreePattern(pointer) }

    /// Tests the element against the compiled path pattern.
    ///
    /// - Parameters:
    ///   - element: The live element to test.
    public func matches(_ element: XMLElement) throws(XMLError) -> Bool {
        defer { withExtendedLifetime(element) {} }
        let status = swiftXMLMatch(pointer, element.pointer)
        guard status >= 0 else { throw .invalidPattern(source) }
        return status == 1
    }
}

extension XMLPattern {
    /// Transfer the compiled pattern into a single-pass element matcher.
    public consuming func stream() throws(XMLError) -> Stream {
        guard let context = swiftXMLStartPattern(pointer) else { throw .invalidPattern(source) }
        return Stream(pattern: self, context: context)
    }

    /// An element-path matcher that tracks nesting as events arrive.
    public struct Stream: ~Copyable {
        private let pattern: XMLPattern
        private let context: SwiftXMLStream
        private var stack: [XMLName] = []
        private var closed = false

        fileprivate init(pattern: consuming XMLPattern, context: SwiftXMLStream) {
            self.pattern = pattern
            self.context = context
        }

        deinit { swiftXMLEndPattern(context) }

        /// True only at the start of a matching element.
        ///
        /// - Parameters:
        ///   - event: The next XML event in document order.
        public mutating func push(_ event: XMLEvent) throws(XMLError) -> Bool {
            switch event {
            case let .startElement(name, _, _):
                guard !closed else { throw .invalidStreamState }
                try validateName(name.localName)
                guard name.namespaceURI?.utf8.contains(0) != true else { throw .invalidContent }
                let status = swiftXMLStepPattern(context, name.localName, name.namespaceURI)
                guard status >= 0 else {
                    closed = true
                    throw .invalidPattern(pattern.source)
                }
                stack.append(name)
                return status == 1
            case let .endElement(name):
                guard stack.last == name else { throw .invalidStreamState }
                guard swiftXMLStepPattern(context, nil, nil) >= 0 else {
                    closed = true
                    throw .invalidPattern(pattern.source)
                }
                stack.removeLast()
                closed = stack.isEmpty
                return false
            default: return false
            }
        }
    }
}
