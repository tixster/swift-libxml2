import CLibXML2

extension XMLDocument {
    /// Resolve a bare ID, element() path or xpointer() expression without a leading '#'.
    /// Only node sets can be represented as XPathNode values.
    ///
    /// - Parameters:
    ///   - source: An XPointer expression without a leading hash sign.
    public func xPointer(_ source: String) throws(XMLError) -> [XPathNode] {
        try XMLFeature.xPointer.require()
        guard !source.isEmpty, !source.utf8.contains(0) else { throw .invalidXPointer(source) }
        guard let context = swiftXMLPointerContext(tree.pointer) else { throw .allocationFailed }
        defer { xmlXPathFreeContext(context) }
        context.pointee.error = { _, _ in }
        guard let result = swiftXMLPointerEval(context, source) else { throw .invalidXPointer(source) }
        defer { xmlXPathFreeObject(result) }
        guard result.pointee.type == XPATH_NODESET,
            case let .nodes(nodes) = try XPathResult(result, tree: tree, source: source)
        else { throw .invalidXPointer(source) }
        return nodes
    }
}

/// Live nodes with the original libxml2 XPointer indices. -1 denotes a whole node.
public struct XPointerRange: Equatable {
    /// The live node at the beginning of the range.
    public let start: XMLNode
    /// The native start position, or -1 for a whole node.
    public let startIndex: Int
    /// The live node at the end of the range.
    public let end: XMLNode
    /// The native end position, or -1 for a whole node.
    public let endIndex: Int
}

extension XMLDocument {
    /// Evaluates a range expression and retains the live endpoint nodes.
    ///
    /// - Parameters:
    ///   - source: An XPointer expression without a leading hash sign.
    public func xPointerRanges(_ source: String) throws(XMLError) -> [XPointerRange] {
        try XMLFeature.xPointerRanges.require()
        return try readRanges(source)
    }

    func readRanges(_ source: String) throws(XMLError) -> [XPointerRange] {
        guard !source.isEmpty, !source.utf8.contains(0) else { throw .invalidXPointer(source) }
        guard let context = swiftXMLPointerContext(tree.pointer) else { throw .allocationFailed }
        defer { xmlXPathFreeContext(context) }
        context.pointee.error = { _, _ in }
        guard let result = swiftXMLPointerEval(context, source) else { throw .invalidXPointer(source) }
        defer { xmlXPathFreeObject(result) }
        var count: Int32 = 0
        guard let table = swiftXMLRanges(result, &count), count > 0 else { throw .invalidXPointer(source) }
        let locations = unsafe Span<xmlXPathObjectPtr?>(_unsafeStart: table, count: Int(count))
        var ranges: [XPointerRange] = []
        for i in locations.indices {
            guard let range = locations[i],
                let first = swiftXMLRangeEndpoint(range, false),
                let last = swiftXMLRangeEndpoint(range, true),
                first.pointee.doc == tree.pointer, last.pointee.doc == tree.pointer
            else { throw .invalidXPointer(source) }
            ranges.append(
                XPointerRange(
                    start: XMLNode(tree: tree, pointer: first),
                    startIndex: Int(range.pointee.index),
                    end: XMLNode(tree: tree, pointer: last),
                    endIndex: Int(range.pointee.index2)
                )
            )
        }
        return ranges
    }
}
