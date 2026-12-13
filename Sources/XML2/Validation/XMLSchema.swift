import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// A reusable, noncopyable schema. Each validation uses a new libxml2 context.
public struct XMLSchema: ~Copyable {
    /// The language used to describe validation rules.
    public enum Kind: Sendable {
        /// Document type definition declarations.
        case dtd
        /// W3C XML Schema.
        case xsd
        /// Relax NG using XML syntax.
        case relaxNG
        /// Schematron rule-based validation.
        case schematron
    }

    // Older libxml2 versions lazily initialize shared schema type registries
    // without synchronization. Swift initializes a static let exactly once.
    private static let initializeTypes: Void = {
        _ = LibXMLRuntime.initialized
        xmlSchemaInitTypes()
        xmlRelaxNGInitTypes()
    }()

    enum Compiled {
        case dtd(xmlDtdPtr)
        case xsd(xmlSchemaPtr)
        case relaxNG(xmlRelaxNGPtr)
        case schematron(SwiftXMLSchematron)
    }

    let compiled: Compiled
    // Document-backed schema parsers may retain pointers into the source tree.
    private let source: XMLDocument.Tree?
    /// The language of the compiled schema.
    public let kind: Kind

    /// Compiles a self-contained schema from a UTF-8 string.
    ///
    /// - Parameters:
    ///   - source: Schema markup or standalone DTD declarations.
    ///   - kind: The validation language of the input.
    public init(_ source: String, kind: Kind) throws(XMLError) {
        try self.init(kind: kind) { log throws(XMLError) in
            if kind == .dtd { return try Self.dtdDocument(source, log: log) }
            return try XMLDocument(source, options: [.rejectDoctype]) { log.entries.append($0) }
        }
    }

    /// Parse a self-contained schema. Standalone DTD declarations use UTF-8.
    ///
    /// - Parameters:
    ///   - data: The input bytes in document order.
    ///   - kind: The validation language of the input.
    public init(data: Data, kind: Kind) throws(XMLError) {
        try self.init(bytes: data.span, kind: kind)
    }

    /// Compiles a self-contained schema from borrowed bytes.
    ///
    /// - Parameters:
    ///   - bytes: The input bytes borrowed for the duration of this call.
    ///   - kind: The validation language of the input.
    public init(bytes: Span<UInt8>, kind: Kind) throws(XMLError) {
        try self.init(kind: kind) { log throws(XMLError) in
            if kind == .dtd {
                let declarations: String
                if #available(anyAppleOS 26.0, *), let text = try? UTF8Span(validating: bytes) {
                    declarations = String(copying: text)
                } else if let text = String(data: XMLDocument.data(bytes), encoding: .utf8) {
                    declarations = text
                } else {
                    throw .invalidSchema(log.messages(or: "Expected UTF-8 DTD declarations"))
                }
                return try Self.dtdDocument(declarations, log: log)
            }
            return try XMLDocument(bytes: bytes, options: [.rejectDoctype]) { log.entries.append($0) }
        }
    }

    // Only private trees are passed to libxml2, which can retain or modify them.
    init(kind: Kind, parse: (ValidationDiagnostics) throws(XMLError) -> XMLDocument) throws(XMLError) {
        _ = Self.initializeTypes
        let log = ValidationDiagnostics()
        let document: XMLDocument
        do {
            document = try parse(log)
        } catch {
            if case .parse = error { throw .invalidSchema(log.messages(or: "Malformed schema")) }
            throw error
        }
        if kind != .dtd { try Self.checkDependencies(document) }
        let tree = document.tree
        let result: Compiled
        switch kind {
        case .dtd:
            guard let dtd = xmlGetIntSubset(tree.pointer), dtd.pointee.children != nil else {
                throw .invalidSchema(log.messages(or: "Expected DTD declarations"))
            }
            result = .dtd(dtd)
        case .xsd:
            result = try Self.compileXSD(xmlSchemaNewDocParserCtxt(tree.pointer), log: log)
        case .relaxNG:
            result = try Self.compileRelaxNG(xmlRelaxNGNewDocParserCtxt(tree.pointer), log: log)
        case .schematron:
            try XMLFeature.schematron.require()
            guard let schema = swiftXMLCompileSchematron(tree.pointer) else {
                throw .invalidSchema(log.messages(or: "Invalid Schematron schema"))
            }
            result = .schematron(schema)
        }
        self.source = tree
        self.compiled = result
        self.kind = kind
    }

    /// Only for trusted XSD or Relax NG files and their entire dependency graph.
    /// libxml2 resolves references relative to the file, using its native loaders.
    ///
    /// - Parameters:
    ///   - url: A trusted local file URL. Dependencies must also be trusted.
    ///   - kind: The validation language of the input.
    public init(trustedFileAt url: URL, kind: Kind) throws(XMLError) {
        try url.requireLocalXMLFile()
        _ = Self.initializeTypes
        let log = ValidationDiagnostics()
        let result: Compiled
        switch kind {
        case .xsd: result = try Self.compileXSD(xmlSchemaNewParserCtxt(url.xmlFilePath), log: log)
        case .relaxNG: result = try Self.compileRelaxNG(xmlRelaxNGNewParserCtxt(url.xmlFilePath), log: log)
        default: throw .invalidSchema(log.messages(or: "Trusted file loading requires XSD or Relax NG"))
        }
        self.compiled = result
        self.source = nil
        self.kind = kind
    }

    deinit {
        switch compiled {
        case .dtd: break  // Owned by source.
        case let .xsd(schema): xmlSchemaFree(schema)
        case let .relaxNG(schema): xmlRelaxNGFree(schema)
        case let .schematron(schema): swiftXMLFreeSchematron(schema)
        }
    }

    private static func dtdDocument(_ declarations: String, log: ValidationDiagnostics) throws(XMLError) -> XMLDocument
    {
        let wrapper = "<!DOCTYPE schema [\(declarations)]><schema/>"
        return try XMLDocument(wrapper) { log.entries.append($0) }
    }

    private static func checkDependencies(_ doc: borrowing XMLDocument) throws(XMLError) {
        let dependencies = """
            //xs:include | //xs:import[@schemaLocation] | //xs:redefine |
            //rng:include | //rng:externalRef | //sch:include
            """
        let references = try doc.xpath(
            "boolean(\(dependencies))",
            namespaces: [
                "xs": "http://www.w3.org/2001/XMLSchema",
                "rng": "http://relaxng.org/ns/structure/1.0",
                "sch": "http://purl.oclc.org/dsdl/schematron",
            ]
        )
        guard references == .boolean(false) else { throw XMLError.externalResourceDenied }
    }

    private static func compileXSD(
        _ parser: xmlSchemaParserCtxtPtr?,
        log: ValidationDiagnostics
    ) throws(XMLError) -> Compiled {
        guard let parser else { throw .allocationFailed }
        defer { xmlSchemaFreeParserCtxt(parser) }
        xmlSchemaSetParserStructuredErrors(parser, ValidationDiagnostics.record, log.userData)
        guard let schema = xmlSchemaParse(parser) else {
            throw .invalidSchema(log.messages(or: "Invalid XML Schema"))
        }
        return .xsd(schema)
    }

    private static func compileRelaxNG(
        _ parser: xmlRelaxNGParserCtxtPtr?,
        log: ValidationDiagnostics
    ) throws(XMLError) -> Compiled {
        guard let parser else { throw .allocationFailed }
        defer { xmlRelaxNGFreeParserCtxt(parser) }
        xmlRelaxNGSetParserStructuredErrors(parser, ValidationDiagnostics.record, log.userData)
        guard let schema = xmlRelaxNGParse(parser) else {
            throw .invalidSchema(log.messages(or: "Invalid Relax NG schema"))
        }
        return .relaxNG(schema)
    }
}
