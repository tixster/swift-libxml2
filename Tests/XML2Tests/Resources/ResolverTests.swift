import Testing
import XML2

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private typealias Document = XML2::XMLDocument
private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Fixtures", isDirectory: true)
private let resources = fixtures.appendingPathComponent("Resources", isDirectory: true)

@Test func resolverFiles() throws {
    let resolver = try XMLResourceResolver.files(in: resources)
    let chapter = try XMLURI(resources.appendingPathComponent("chapter.xml").absoluteString)
    let doc = try Document(resource: chapter, resolver: resolver)
    #expect(doc.root?.text == "Привет")
    #expect(doc.root?.baseURI == chapter)
    for path in ["../Validation/main.xsd", "%2e%2e/Validation/main.xsd", "note.txt%00", "missing"] {
        let uri = try XMLURI(resources.absoluteString + path)
        #expect(throws: XMLError.externalResourceDenied) { try resolver.data(for: uri) }
    }
    let network = try XMLURI("https://example.invalid/note")
    #expect(throws: XMLError.externalResourceDenied) { try resolver.data(for: network) }
}

@Test func resolverCatalog() throws {
    let catalog = try XMLCatalog(trustedFileAt: resources.appendingPathComponent("catalog.xml"))
    let resolver = try XMLResourceResolver.files(in: resources).using(catalog)
    let doc = try Document(resource: XMLURI("urn:book"), resolver: resolver)
    #expect(doc.root?.name == "chapter")
    let note = try resolver.data(for: XMLURI("https://example.invalid/note"))
    #expect(String(decoding: note, as: UTF8.self) == "a & b")
}

@Test func resolverIncludes() throws {
    let doc = try Document(
        """
        <r xmlns:xi="http://www.w3.org/2001/XInclude" xml:base="parts/"><xi:include href="a.xml"/></r>
        """
    )
    let base = try XMLURI("https://example.invalid/doc.xml")
    let first = try base.resolving("parts/a.xml")
    let next = try first.resolving("text.txt")
    var requests: [XMLURI] = []
    let resolver = XMLResourceResolver(allowing: [first, next]) { uri in
        requests.append(uri)
        if uri == first {
            return Data(
                #"<p xmlns:xi="http://www.w3.org/2001/XInclude"><xi:include href="text.txt" parse="text"/></p>"#.utf8
            )
        }
        return Data("Привет & <".utf8)
    }
    let result = try doc.resolvingXIncludes(baseURI: base, resolver: resolver)
    #expect(requests == [first, next])
    #expect(result.root?.text == "Привет & <")
    #expect(doc.root?.children.first?.name == "include")
    #expect(throws: XMLError.externalResourceDenied) { try resolver.data(for: base) }
    #expect(requests.count == 2)
}

@Test func resolverCycle() throws {
    let source = #"<xi:include xmlns:xi="http://www.w3.org/2001/XInclude" href="again.xml"/>"#
    let doc = try Document(source)
    let base = try XMLURI("file:///root.xml")
    let resolver = XMLResourceResolver { _ in Data(source.utf8) }
    #expect(throws: XMLError.externalResourceDenied) {
        _ = try doc.resolvingXIncludes(baseURI: base, resolver: resolver)
    }
}

@Test(arguments: [XMLSchema.Kind.relaxNG, .xsd])
func resolverSchema(_ kind: XMLSchema.Kind) throws {
    let directory = fixtures.appendingPathComponent("Validation", isDirectory: true)
    let resolver = try XMLResourceResolver.files(in: directory)
    let uri = try XMLURI(directory.appendingPathComponent(kind == .xsd ? "main.xsd" : "main.rng").absoluteString)
    let schema = try XMLSchema(resource: uri, kind: kind, resolver: resolver)
    let doc = try Document("<price>20</price>")
    #expect(try doc.validate(against: schema).isValid)
    let limited = XMLResourceResolver(allowing: [uri]) { try resolver.data(for: $0) }
    #expect(throws: XMLError.externalResourceDenied) { _ = try XMLSchema(resource: uri, kind: kind, resolver: limited) }
}

@Test func resolverDTD() throws {
    let uri = try XMLURI("urn:price")
    let resolver = XMLResourceResolver { _ in Data("<!ELEMENT price (#PCDATA)>".utf8) }
    let schema = try XMLSchema(resource: uri, kind: .dtd, resolver: resolver)
    let doc = try Document("<price>42</price>")
    #expect(try doc.validate(against: schema).isValid)
}

@Test func resolverSymlinks() throws {
    let manager = FileManager.default
    let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try manager.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: directory) }
    try manager.createSymbolicLink(at: directory.appendingPathComponent("nested"), withDestinationURL: resources)
    try manager.createSymbolicLink(
        at: directory.appendingPathComponent("link"),
        withDestinationURL: resources.appendingPathComponent("chapter.xml")
    )
    let resolver = try XMLResourceResolver.files(in: directory)
    for name in ["nested/chapter.xml", "link"] {
        let target = try XMLURI(directory.appendingPathComponent(name).absoluteString)
        #expect(throws: XMLError.externalResourceDenied) { try resolver.data(for: target) }
    }
}

@Test func resolverFailures() throws {
    let base = try XMLURI("https://example.invalid/doc.xml")
    let denied = XMLResourceResolver { _ in throw XMLError.streamIO("unavailable") }
    #expect(throws: XMLError.streamIO("unavailable")) { _ = try Document(resource: base, resolver: denied) }
    let xml = XMLResourceResolver { _ in Data("<!DOCTYPE r><r/>".utf8) }
    #expect(throws: XMLError.self) { _ = try Document(resource: base, resolver: xml, options: [.recover]) }
    let importing = XMLResourceResolver { _ in
        Data(#"<schema xmlns="http://www.w3.org/2001/XMLSchema"><import schemaLocation="other.xsd"/></schema>"#.utf8)
    }
    #expect(throws: XMLError.externalResourceDenied) {
        _ = try XMLSchema(resource: base, kind: .xsd, resolver: importing)
    }
}

@Test func resolverDocumentBase() throws {
    let source = try XMLURI("https://example.invalid/books/doc.xml")
    let chapter = try source.resolving("chapter.xml")
    let resolver = XMLResourceResolver(allowing: [source, chapter]) { uri in
        if uri == chapter { return Data("<chapter/>".utf8) }
        return Data(#"<xi:include xmlns:xi="http://www.w3.org/2001/XInclude" href="chapter.xml"/>"#.utf8)
    }
    let doc = try Document(resource: source, resolver: resolver)
    let result = try doc.resolvingXIncludes(resolver: resolver)
    #expect(result.root?.baseURI == chapter)
    #expect(result.root?.name == "chapter")
    #expect(doc.root?.name == "include")
}

@Test func resolverLocalUnicodeFile() throws {
    let manager = FileManager.default
    let directory = manager.temporaryDirectory.appendingPathComponent("XML2 " + UUID().uuidString, isDirectory: true)
    try manager.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: directory) }
    let file = directory.appendingPathComponent("книга 🦊.xml")
    let data = Data("<book/>".utf8)
    try data.write(to: file)
    let resolver = try XMLResourceResolver.files(in: directory)
    #expect(try resolver.data(for: XMLURI(file.absoluteString)) == data)
    #if os(Windows)
        for suffix in ["file:stream", "..%5Cother.xml"] {
            let uri = try XMLURI(directory.absoluteString + suffix)
            #expect(throws: XMLError.externalResourceDenied) { try resolver.data(for: uri) }
        }
    #endif
}
