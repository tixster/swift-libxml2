import Testing
import XML2

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private typealias Document = XML2::XMLDocument

private let dtd = """
    <!ELEMENT book (#PCDATA)>
    <!ATTLIST book id CDATA #REQUIRED>
    """
private let xsd = """
    <xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema">
        <xs:element name="book">
            <xs:complexType mixed="true">
                <xs:attribute name="id" type="xs:integer" use="required"/>
            </xs:complexType>
        </xs:element>
    </xs:schema>
    """
private let rng = """
    <element xmlns="http://relaxng.org/ns/structure/1.0" name="book">
        <attribute name="id"><text/></attribute>
        <text/>
    </element>
    """
private let sch = """
    <schema xmlns="http://purl.oclc.org/dsdl/schematron">
        <pattern id="books">
            <rule context="book">
                <assert test="@id">Missing book identifier</assert>
            </rule>
        </pattern>
    </schema>
    """

@Test(arguments: [XMLSchema.Kind.dtd, .xsd, .relaxNG, .schematron])
func reusableSchema(kind: XMLSchema.Kind) throws {
    let source =
        switch kind {
        case .dtd: dtd
        case .xsd: xsd
        case .relaxNG: rng
        case .schematron: sch
        }
    if kind == .schematron && !XMLFeature.schematron.isAvailable {
        #expect(throws: XMLError.unavailableFeature(.schematron)) { _ = try XMLSchema(source, kind: kind) }
        return
    }
    let schema = try XMLSchema(source, kind: kind)
    let doc = try Document("<book>Swift</book>")
    let invalid = try doc.validate(against: schema)
    #expect(!invalid.isValid)
    let diagnostic = try #require(invalid.diagnostics.first)
    #expect(!diagnostic.message.isEmpty)
    if kind == .schematron { #expect(diagnostic.message.contains("Missing book identifier")) }
    let element = doc.root
    let book = try #require(element)
    try book.setAttribute("id", value: "42")
    let valid = try doc.validate(against: schema)
    #expect(valid.isValid)
    #expect(valid.diagnostics.isEmpty)
    #expect(book.text == "Swift")
    let another = try Document("<book/>")
    #expect(try !another.validate(against: schema).isValid)
}

@Test(arguments: [XMLSchema.Kind.dtd, .xsd, .relaxNG, .schematron])
func malformedSchema(kind: XMLSchema.Kind) {
    do {
        _ = try XMLSchema(kind == .dtd ? "<!ELEMENT broken" : "<broken>", kind: kind)
        Issue.record("Accepted a malformed schema")
    } catch {
        guard case let .invalidSchema(messages) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(!messages.isEmpty)
    }
}

@Test func embeddedDTD() throws {
    let doc = try Document("<!DOCTYPE book [\(dtd)]><book/>")
    #expect(try !doc.validateDTD().isValid)
    try doc.root?.setAttribute("id", value: "1")
    #expect(try doc.validateDTD().isValid)
    let noDTD = try Document("<book/>")
    #expect(throws: XMLError.missingDTD) { try noDTD.validateDTD() }
    let external = try Document("<!DOCTYPE book SYSTEM 'urn:test'><book/>")
    #expect(throws: XMLError.externalResourceDenied) { try external.validateDTD() }
}

@Test func schemaInputsAndDiagnostics() throws {
    let data = Data(xsd.utf8)
    let schema = try XMLSchema(bytes: data.span, kind: .xsd)
    let doc = try Document("<book id='oops'/>")
    let report = try doc.validate(against: schema)
    #expect(!report.isValid)
    #expect(report.diagnostics.first?.line == 1)
    #expect(report.diagnostics.first?.code != 0)
    #expect(report.diagnostics.first?.message.contains("oops") == true)
    let invalid = "<xs:schema xmlns:xs='http://www.w3.org/2001/XMLSchema'><xs:element/></xs:schema>"
    #expect(throws: XMLError.self) { _ = try XMLSchema(data: Data(invalid.utf8), kind: .xsd) }
}

@Test(arguments: [XMLSchema.Kind.xsd, .relaxNG])
func localDependencies(kind: XMLSchema.Kind) throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures/Validation")
        .appendingPathComponent(kind == .xsd ? "main.xsd" : "main.rng")
    let data = try Data(contentsOf: url)
    #expect(throws: XMLError.externalResourceDenied) { _ = try XMLSchema(data: data, kind: kind) }
    let schema = try XMLSchema(trustedFileAt: url, kind: kind)
    let valid = try Document("<price>20</price>")
    let invalid = try Document("<wrong/>")
    #expect(try valid.validate(against: schema).isValid)
    #expect(try !invalid.validate(against: schema).isValid)
}

@Test func dtdRootName() throws {
    let doc = try Document("<!DOCTYPE a [<!ELEMENT a EMPTY><!ELEMENT b EMPTY>]><b/>")
    #expect(try !doc.validateDTD().isValid)
}

@Test func concurrentSchemaCompilation() async throws {
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for index in 0..<24 {
            group.addTask {
                let schema = try XMLSchema(
                    index.isMultiple(of: 2) ? xsd : rng,
                    kind: index.isMultiple(of: 2) ? .xsd : .relaxNG
                )
                let doc = try Document("<book id='1'>Swift</book>")
                return try doc.validate(against: schema).isValid
            }
        }
        for try await valid in group { #expect(valid) }
    }
}

@Test func schemaSourceLifetime() throws {
    func compile() throws -> XMLSchema {
        let bytes = ContiguousArray(("#" + xsd + "#").utf8)
        return try XMLSchema(bytes: bytes.span.extracting(1..<(bytes.count - 1)), kind: .xsd)
    }
    let schema = try compile()
    let book = try Document("<book id='5'/>")
    #expect(try book.validate(against: schema).isValid)
}

@Test func externalReferencesRequireExplicitTrust() {
    let source = "<externalRef xmlns='http://relaxng.org/ns/structure/1.0' href='other.rng'/>"
    #expect(throws: XMLError.externalResourceDenied) { _ = try XMLSchema(source, kind: .relaxNG) }
    let url = URL(string: "https://example.invalid/schema.xsd")!
    #expect(throws: XMLError.externalResourceDenied) { _ = try XMLSchema(trustedFileAt: url, kind: .xsd) }
}
