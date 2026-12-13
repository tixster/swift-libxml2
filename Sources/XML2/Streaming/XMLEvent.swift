/// The expanded name of a streamed element, including its original prefix.
public struct XMLName: Equatable, Sendable {
    /// The name without its optional namespace prefix.
    public let localName: String
    /// The namespace prefix, or nil for an unprefixed name.
    public let prefix: String?
    /// The expanded namespace URI, or nil for an unqualified name.
    public let namespaceURI: String?

    /// Creates an expanded name while preserving its original prefix.
    ///
    /// - Parameters:
    ///   - localName: The unprefixed local part of the name.
    ///   - prefix: The prefix as written, or nil for no prefix.
    ///   - namespaceURI: The URI qualifying this name, if any.
    public init(_ localName: String, prefix: String? = nil, namespaceURI: String? = nil) {
        self.localName = localName
        self.prefix = prefix
        self.namespaceURI = namespaceURI
    }
}

/// Owned snapshots. Empty elements produce both a start and an end event.
/// Adjacent text events may be split at arbitrary character boundaries.
public enum XMLEvent: Equatable, Sendable {
    /// An opening tag with its expanded name, attributes and namespace declarations.
    case startElement(XMLName, attributes: [XMLAttribute], namespaces: [XMLNamespace])
    /// The closing event for the given expanded name.
    case endElement(XMLName)
    /// Decoded character data.
    case text(String)
    /// A CDATA section with literal character data.
    case cdata(String)
    /// An XML comment without its delimiters.
    case comment(String)
    /// A processing instruction with its target and data.
    case processingInstruction(target: String, data: String)
}
