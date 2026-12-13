import CLibXML2

/// A declaration snapshot. External entities are never fetched by this lookup.
public struct XMLEntity: Equatable, Sendable {
    /// The declaration category of an XML entity.
    public enum Kind: Sendable {
        /// One of the five predefined XML entities.
        case predefined
        /// A general entity declared with replacement text.
        case internalGeneral
        /// An external replacement parsed as XML.
        case externalParsed
        /// An external resource described by a notation.
        case externalUnparsed
        /// A parameter entity used in a DTD.
        case parameter
    }
    /// The category of this declaration.
    public let kind: Kind
    /// The declared entity name without delimiters.
    public let name: String
    /// The stored replacement text, if available.
    public let content: String?
    /// The external system identifier, if declared.
    public let systemID: String?
    /// The external public identifier, if declared.
    public let publicID: String?
}

extension XMLDocument {
    /// Copies a declaration without loading external content.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - parameter: Whether to look up a parameter entity instead of a general entity.
    public func entity(named name: String, parameter: Bool = false) -> XMLEntity? {
        guard !name.utf8.contains(0) else { return nil }
        defer { withExtendedLifetime(tree) {} }
        let found = parameter ? xmlGetParameterEntity(tree.pointer, name) : xmlGetDocEntity(tree.pointer, name)
        guard let entity = found?.pointee else { return nil }
        let kind: XMLEntity.Kind =
            switch entity.etype {
            case XML_INTERNAL_PREDEFINED_ENTITY: .predefined
            case XML_INTERNAL_GENERAL_ENTITY: .internalGeneral
            case XML_EXTERNAL_GENERAL_PARSED_ENTITY: .externalParsed
            case XML_EXTERNAL_GENERAL_UNPARSED_ENTITY: .externalUnparsed
            default: .parameter
            }
        return XMLEntity(
            kind: kind,
            name: name,
            content: entity.content.map { String(cString: $0) },
            systemID: entity.SystemID.map { String(cString: $0) },
            publicID: entity.ExternalID.map { String(cString: $0) }
        )
    }
}

/// Editable literal values for a new document's internal DTD subset.
public struct XMLEntityDeclarations: Sendable {
    private var values: [String: String] = [:]

    /// Creates an empty set of internal entity declarations.
    public init() {}

    /// Reads or replaces a literal value. Assign nil to remove the declaration.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    public subscript(_ name: String) -> String? {
        get { values[name] }
        set { values[name] = newValue }
    }

    /// Parse XML markup as the content of a new root. Values never introduce markup.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - contentXML: XML markup to parse inside the new root.
    public func document(root name: String, contentXML: String) throws(XMLError) -> XMLDocument {
        _ = LibXMLRuntime.initialized
        try validateName(name)
        var source = "<!DOCTYPE \(name) ["
        for (key, value) in values.sorted(by: { $0.key < $1.key }) {
            try validateName(key)
            guard xmlGetPredefinedEntity(key) == nil else { throw .invalidName(key) }
            try validateContent(value)
            source += "<!ENTITY \(key) \""
            // The DTD parser and the subsequent replacement-text parser each
            // process references. Keep ampersands and '<' escaped until use.
            for scalar in value.unicodeScalars {
                switch scalar {
                case "&": source += "&amp;"
                case "<": source += "&lt;"
                case ">": source += "&gt;"
                case "\"": source += "&quot;"
                case "%": source += "&#37;"
                case "\r": source += "&#38;#13;"
                default: source.unicodeScalars.append(scalar)
                }
            }
            source += "\">"
        }
        source += "]><\(name)>\(contentXML)</\(name)>"
        return try XMLDocument(source)
    }
}
