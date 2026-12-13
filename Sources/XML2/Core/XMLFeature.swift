import CLibXML2

/// Optional modules supplied by the linked libxml2.
public enum XMLFeature: CaseIterable, Sendable {
    /// Canonical XML serialization.
    case canonicalization
    /// XPointer node-set evaluation.
    case xPointer
    /// Native XML inclusion processing.
    case xInclude
    /// Native resolution through XML catalog files.
    case catalog
    /// Compiled element path matching.
    case pattern
    /// XML Schema regular expression matching.
    case regularExpression
    /// Compilation and progressive execution of token grammars.
    case automata
    /// Evaluates a range expression and retains the live endpoint nodes.
    case xPointerRanges
    /// Schematron rule-based validation.
    case schematron

    /// Whether the build and linked runtime support this feature.
    public var isAvailable: Bool {
        _ = LibXMLRuntime.initialized
        let feature: xmlFeature =
            switch self {
            case .canonicalization: XML_WITH_C14N
            case .xPointer: XML_WITH_XPTR
            case .xInclude: XML_WITH_XINCLUDE
            case .catalog: XML_WITH_CATALOG
            case .pattern: XML_WITH_PATTERN
            case .regularExpression: XML_WITH_REGEXP
            case .automata: XML_WITH_AUTOMATA
            case .schematron: XML_WITH_SCHEMATRON
            case .xPointerRanges: XML_WITH_XPTR
            }
        return swiftXMLHasFeature(feature) != 0 && (self != .xPointerRanges || Self.hasRanges)
    }

    private static let hasRanges = swiftXMLSupportsRanges()

    private static func swiftXMLSupportsRanges() -> Bool {
        guard let doc = try? XMLDocument("<r><a/><b/></r>") else { return false }
        return (try? doc.readRanges("xpointer(/r/a/range-to(/r/b))").count) == 1
    }

    func require() throws(XMLError) {
        guard isAvailable else { throw .unavailableFeature(self) }
    }
}

/// libxml2's C14N and pattern APIs require a null-terminated array of C strings.
struct XMLStringTable: ~Copyable {
    var entries: [UnsafeMutablePointer<xmlChar>?] = []

    init(_ strings: [String]) throws(XMLError) {
        var table: [UnsafeMutablePointer<xmlChar>?] = []
        for string in strings {
            guard let copy = xmlStrdup(string) else {
                for entry in table { swiftXMLFree(entry) }
                throw .allocationFailed
            }
            table.append(copy)
        }
        table.append(nil)
        entries = table
    }

    deinit { for case let entry? in entries { swiftXMLFree(entry) } }
}
