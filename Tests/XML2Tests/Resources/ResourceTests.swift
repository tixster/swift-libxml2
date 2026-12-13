import Testing
import XML2

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private typealias Document = XML2::XMLDocument
private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Fixtures/Resources", isDirectory: true)

@Test func canonicalBytes() throws {
    let source = try Data(contentsOf: fixtures.appendingPathComponent("canonical.xml"))
    let expected = try Data(contentsOf: fixtures.appendingPathComponent("canonical.expected"))
    let doc = try Document(data: source)
    #expect(try doc.canonicalized() == expected)
    #expect(try doc.canonicalized(mode: .version1_1) == expected)
    let comments = try doc.canonicalized(withComments: true)
    #expect(comments == Data("<!--before-->\n".utf8) + expected + Data("\n<!--after-->".utf8))
    let original = try Document("<r xmlns:p='urn:p'><a/></r>")
    #expect(try original.canonicalized(mode: .exclusive1_0) == Data("<r><a></a></r>".utf8))
    let inclusive = try original.canonicalized(mode: .exclusive1_0, inclusivePrefixes: ["p"])
    #expect(inclusive == Data("<r xmlns:p=\"urn:p\"><a></a></r>".utf8))
    #expect(throws: XMLError.invalidNamespace("p")) { try original.canonicalized(inclusivePrefixes: ["p"]) }
}

@Test func xIncludeCopiesAndResolves() throws {
    let doc = try Document(
        """
        <book xmlns:xi="http://www.w3.org/2001/XInclude"><xi:include href="chapter.xml"/><xi:include href="note.txt" parse="text"/></book>
        """
    )
    let original = doc.root?.children.first
    let expanded = try doc.resolvingXIncludes(trustedBaseURL: fixtures.appendingPathComponent("book.xml"))
    #expect(expanded.root?.children.map(\.name) == ["chapter"])
    #expect(expanded.root?.text == "Приветa & b")
    #expect(expanded.root?.childNodes.map(\.kind) == [.element, .text])
    #expect(doc.root?.children.count == 2)
    #expect(original?[attribute: "href"] == "chapter.xml")
    #expect(original?.parent?.name == "book")
    let remote = try #require(URL(string: "https://example.invalid/"))
    #expect(throws: XMLError.externalResourceDenied) { _ = try doc.resolvingXIncludes(trustedBaseURL: remote) }
}

@Test func privateCatalog() throws {
    let catalog = try XMLCatalog(trustedFileAt: fixtures.appendingPathComponent("catalog.xml"))
    #expect(catalog.resolve(uri: "urn:book")?.hasSuffix("/chapter.xml") == true)
    #expect(catalog.resolve(publicID: "-//Example//Book//EN")?.hasSuffix("/chapter.xml") == true)
    #expect(catalog.resolve(systemID: "https://example.invalid/note")?.hasSuffix("/note.txt") == true)
    #expect(catalog.resolve(uri: "urn:missing") == nil)
    #expect(throws: XMLError.catalogLoadFailed) {
        _ = try XMLCatalog(trustedFileAt: fixtures.appendingPathComponent("chapter.xml"))
    }
}

@Test func uriComponentsAndResolution() throws {
    let uri = try XMLURI("https://example.org:8443/books/my%20book.xml?q=a%26b#ch1")
    #expect(uri.scheme == "https")
    #expect(uri.host == "example.org")
    #expect(uri.port == 8443)
    #expect(uri.path == "/books/my%20book.xml")
    #expect(uri.query == "q=a%26b")
    #expect(uri.fragment == "ch1")
    let base = try XMLURI("https://example.org/books/book.xml")
    let target = try base.resolving("../images/cover.png")
    #expect(target.string == "https://example.org/images/cover.png")
    #expect(try target.relative(to: base).string == "../images/cover.png")
    let doc = try Document("<r xml:base='https://example.org/'><a xml:base='one/'/></r>")
    #expect(doc.root?.children.first?.baseURI?.string == "https://example.org/one/")
    #expect(throws: XMLError.invalidURI("a\0b")) { _ = try XMLURI("a\0b") }
}

@Test func entitySnapshots() throws {
    let doc = try Document(
        """
        <!DOCTYPE r [<!ENTITY hi 'hello'><!ENTITY ref SYSTEM 'urn:test'><!ENTITY % par 'example'>]><r>&hi;</r>
        """
    )
    #expect(doc.entity(named: "hi")?.content == "hello")
    #expect(doc.entity(named: "amp")?.kind == .predefined)
    #expect(doc.entity(named: "missing") == nil)
    #expect(doc.entity(named: "ref")?.kind == .externalParsed)
    #expect(doc.entity(named: "ref")?.systemID == "urn:test")
    #expect(doc.entity(named: "par", parameter: true)?.content == "example")
}

@Test func selectedCanonicalBytes() throws {
    let doc = try Document("<r xmlns:b='urn:b'><b:book z='2' a='1'>hi<!--note--></b:book><other/></r>")
    let bytes = try doc.canonicalized(
        selecting: "//p:book/descendant-or-self::node() | //p:book/@* | //p:book/namespace::*",
        namespaces: ["p": "urn:b"]
    )
    #expect(String(decoding: bytes, as: UTF8.self) == #"<b:book xmlns:b="urn:b" a="1" z="2">hi</b:book>"#)
    #expect(try doc.canonicalized(selecting: "//missing").isEmpty)
    #expect(throws: XMLError.expectedNodeSet) { try doc.canonicalized(selecting: "count(//*)") }
}

@Test func localCatalogOverrides() throws {
    var catalog = XMLCatalog()
    catalog[.uri("urn:book")] = try XMLURI("urn:first")
    catalog[.uri("urn:book")] = try XMLURI("urn:second")
    #expect(catalog.resolve(uri: "urn:book") == "urn:second")
    catalog[.uri("urn:book")] = nil
    #expect(catalog.resolve(uri: "urn:book") == nil)
    var file = try XMLCatalog(trustedFileAt: fixtures.appendingPathComponent("catalog.xml"))
    file[.systemID("https://example.invalid/note")] = try XMLURI("urn:note")
    #expect(file.resolve(systemID: "https://example.invalid/note") == "urn:note")
    file[.systemID("https://example.invalid/note")] = nil
    #expect(file.resolve(systemID: "https://example.invalid/note")?.hasSuffix("note.txt") == true)
}

@Test func literalEntities() throws {
    var declarations = XMLEntityDeclarations()
    let literal = "☀️ <item/> &other; 50% \" ' ]]>\r"
    declarations["title"] = literal
    let doc = try declarations.document(root: "r", contentXML: "<book>&title;</book>")
    #expect(doc.root?.text == literal)
    let copy = try Document(data: doc.serialized())
    #expect(copy.root?.text == literal)
    declarations["title"] = "new"
    let updated = try declarations.document(root: "r", contentXML: "&title;")
    #expect(updated.root?.text == "new")
    #expect(doc.root?.text == literal)
    declarations["amp"] = "forbidden"
    #expect(throws: XMLError.invalidName("amp")) { _ = try declarations.document(root: "r", contentXML: "") }
}
