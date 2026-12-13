import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension XMLDocument {
    /// The algorithm used to normalize an XML node set.
    public enum Canonicalization: Int32, Sendable {
        /// Canonical XML 1.0.
        case version1_0 = 0
        /// Exclusive XML Canonicalization 1.0.
        case exclusive1_0 = 1
        /// Canonical XML 1.1.
        case version1_1 = 2
    }

    /// Canonicalize the current XML tree to UTF-8. Exclusive mode accepts
    /// inclusive prefixes, with "#default" denoting the default namespace.
    ///
    /// - Parameters:
    ///   - mode: The canonical XML algorithm.
    ///   - withComments: Whether to retain selected comments.
    ///   - inclusivePrefixes: Prefixes to retain in exclusive mode. Use `#default` for the default namespace.
    public func canonicalized(
        mode: Canonicalization = .version1_0,
        withComments: Bool = false,
        inclusivePrefixes: [String] = []
    ) throws(XMLError) -> Data {
        try canonicalBytes(nil, mode, withComments, inclusivePrefixes)
    }

    /// Canonicalize exactly the XPath node set, including only selected attributes and namespaces.
    ///
    /// - Parameters:
    ///   - xpath: An XPath expression selecting a node set.
    ///   - namespaces: Prefix-to-URI bindings used when compiling or evaluating the expression.
    ///   - mode: The canonical XML algorithm.
    ///   - withComments: Whether to retain selected comments.
    ///   - inclusivePrefixes: Prefixes to retain in exclusive mode. Use `#default` for the default namespace.
    public func canonicalized(
        selecting xpath: String,
        namespaces: [String: String] = [:],
        mode: Canonicalization = .version1_0,
        withComments: Bool = false,
        inclusivePrefixes: [String] = []
    ) throws(XMLError) -> Data {
        guard !xpath.utf8.contains(0) else { throw .invalidXPath(xpath) }
        let context = try xpathContext(namespaces: namespaces)
        context.resetOrigin()
        guard let result = xmlXPathEvalExpression(xpath, context.pointer) else { throw .invalidXPath(xpath) }
        defer { xmlXPathFreeObject(result) }
        guard result.pointee.type == XPATH_NODESET else { throw .expectedNodeSet }
        return try canonicalBytes(result, mode, withComments, inclusivePrefixes)
    }

    private func canonicalBytes(
        _ selection: xmlXPathObjectPtr?,
        _ mode: Canonicalization,
        _ withComments: Bool,
        _ inclusivePrefixes: [String]
    ) throws(XMLError) -> Data {
        try XMLFeature.canonicalization.require()
        guard format == .xml else { throw .invalidTreeOperation }
        for prefix in inclusivePrefixes {
            guard mode == .exclusive1_0, !prefix.isEmpty, !prefix.utf8.contains(0),
                prefix == "#default" || xmlValidateNCName(prefix, 0) == 0
            else {
                throw .invalidNamespace(prefix)
            }
        }
        // A null set means the whole document to libxml2.
        let nodes = selection?.pointee.nodesetval
        if selection != nil && (nodes?.pointee.nodeNr ?? 0) == 0 { return Data() }
        var prefixes = try XMLStringTable(inclusivePrefixes)
        var length: Int32 = -1
        defer { withExtendedLifetime(tree) {} }
        let bytes = swiftXMLCanonicalize(
            tree.pointer,
            nodes,
            mode.rawValue,
            withComments ? 1 : 0,
            &prefixes.entries,
            &length
        )
        defer { if let bytes { swiftXMLFree(bytes) } }
        if length == 0 { return Data() }
        guard length > 0, let bytes else { throw .canonicalizationFailed }
        let span = unsafe Span<UInt8>(_unsafeStart: bytes, count: Int(length))
        return Self.data(span)
    }
}
