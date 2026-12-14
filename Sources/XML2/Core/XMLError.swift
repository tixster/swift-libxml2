/// Failures reported by parsing, querying, editing, validation and resource loading.
public enum XMLError: Error, Equatable, Sendable {
    /// The input exceeds the byte count accepted by libxml2.
    case inputTooLarge
    /// The operation conflicts with the current stream state or nesting.
    case invalidStreamState
    /// An input or output callback failed with the supplied message.
    case streamIO(String)
    /// A required native allocation failed.
    case allocationFailed
    /// Parsing failed at the reported line and column with a diagnostic message.
    case parse(message: String, line: Int, column: Int)
    /// The supplied name is invalid or reserved for this operation.
    case invalidName(String)
    /// Schema compilation failed with the collected diagnostics.
    case invalidSchema([XMLDiagnostic])
    /// The validator could not complete its work. The payload contains its diagnostics.
    case validationFailed([XMLDiagnostic])
    /// The document has no internal DTD subset to validate.
    case missingDTD
    /// The requested dependency, path or inclusion depth violates the resource policy.
    case externalResourceDenied
    /// The value contains characters or delimiters forbidden in this context.
    case invalidContent
    /// The requested optional module is unavailable in this build or runtime.
    case unavailableFeature(XMLFeature)
    /// The supplied URI reference could not be parsed or resolved.
    case invalidURI(String)
    /// The expression failed or returned an unsupported location type.
    case invalidXPointer(String)
    /// The supplied tree pattern could not be compiled or matched.
    case invalidPattern(String)
    /// The XML Schema regular expression could not be compiled or executed.
    case invalidRegularExpression(String)
    /// The token grammar or execution state is invalid.
    case invalidAutomata
    /// An inclusion failed or requested unsupported inclusion semantics.
    case includeFailed
    /// The trusted file could not be loaded as an XML catalog.
    case catalogLoadFailed
    /// The selected tree could not be canonicalized.
    case canonicalizationFailed
    /// The requested edit or operation is incompatible with this tree.
    case invalidTreeOperation
    /// A subtree depends on entity declarations in its original document.
    case crossDocumentEntityReference
    /// The supplied prefix or namespace binding is invalid.
    case invalidNamespace(String)
    /// The supplied XPath expression could not be compiled or evaluated.
    case invalidXPath(String)
    /// The CSS selector is malformed or uses unsupported syntax.
    case invalidSelector(String)
    /// The named variable could not be bound or removed.
    case invalidXPathVariable(String)
    /// The named extension function could not be registered or executed.
    case invalidXPathFunction(String)
    /// A scalar result was supplied where a node set was required.
    case expectedNodeSet
    /// The XPath result was not a string.
    case expectedXPathString
    /// The XPath result was not a number.
    case expectedXPathNumber
    /// The XPath result was not a Boolean.
    case expectedXPathBoolean
    /// The serializer could not produce the requested output.
    case serializationFailed
    /// The destination is too small. The associated count gives the required bytes.
    case insufficientCapacity(required: Int)
}
