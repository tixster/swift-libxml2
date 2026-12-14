import CLibXML2

/// An immutable URI reference. Components preserve percent escapes.
public struct XMLURI: Equatable, Sendable, CustomStringConvertible {
    /// The URI reference as supplied by the caller.
    public let string: String
    /// The scheme name, or nil for a relative reference.
    public let scheme: String?
    /// The server name, when an authority specifies one.
    public let host: String?
    /// The positive port number reported by libxml2, if present.
    public let port: Int?
    /// The path component with percent escapes preserved.
    public let path: String?
    /// The raw query without its leading question mark.
    public let query: String?
    /// The fragment without its leading hash sign.
    public let fragment: String?
    /// The original URI reference.
    public var description: String { string }

    /// Parses an absolute URI or relative URI reference.
    ///
    /// - Parameters:
    ///   - source: A URI reference with any percent escapes preserved.
    public init(_ source: String) throws(XMLError) {
        _ = LibXMLRuntime.initialized
        guard !source.utf8.contains(0), let uri = xmlParseURIRaw(source, 1) else { throw .invalidURI(source) }
        defer { xmlFreeURI(uri) }
        let fields = uri.pointee
        string = source
        scheme = fields.scheme.map { String(cString: $0) }
        host = fields.server.map { String(cString: $0) }
        port = fields.port > 0 ? Int(fields.port) : nil
        path = fields.path.map { String(cString: $0) }
        query = fields.query_raw.map { String(cString: $0) }
        fragment = fields.fragment.map { String(cString: $0) }
    }

    /// Resolves a relative or absolute reference using this URI as its base.
    ///
    /// - Parameters:
    ///   - reference: A URI reference to resolve.
    public func resolving(_ reference: String) throws(XMLError) -> Self {
        guard !reference.utf8.contains(0),
            let resolved = OwnedXMLString(xmlBuildURI(reference, string))?.string
        else {
            throw .invalidURI(reference)
        }
        return try Self(resolved)
    }

    /// Computes a URI reference relative to another URI.
    ///
    /// - Parameters:
    ///   - base: The URI to use as the starting location.
    public func relative(to base: Self) throws(XMLError) -> Self {
        guard let relative = OwnedXMLString(xmlBuildRelativeURI(string, base.string))?.string else {
            throw .invalidURI(string)
        }
        return try Self(relative)
    }
}

extension XMLElement {
    /// The effective XML or HTML base, including the supplied document location.
    public var baseURI: XMLURI? {
        defer { withExtendedLifetime(tree) {} }
        if tree.isHTML { return tree.htmlBaseURI }
        guard let value = OwnedXMLString(xmlNodeGetBase(tree.pointer, pointer))?.string else { return nil }
        return try? XMLURI(value)
    }
}
