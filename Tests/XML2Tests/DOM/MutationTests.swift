import XML2
import Testing

@Test func buildAndReparse() throws {
    let books = XMLNamespace(uri: "urn:books")
    let meta = XMLNamespace(prefix: "m", uri: "urn:meta")
    let doc = try XMLDocument(root: "books", namespace: books)
    let element = doc.root
    let root = try #require(element)
    let book = try root.appendElement("book")
    try book.setAttribute("id", value: "1")
    try book.setAttribute("id", value: "2 & \"三\"", namespace: meta)
    let snapshot = book.attributes
    try book.setAttribute("id", value: "3")
    try book.appendText("<hello> & ")
    try book.appendCDATA("世界 🦊 <&>")
    try book.appendComment("note")
    let author = try book.appendElement("author", namespace: meta)
    try author.appendText("Иван")
    #expect(author.namespaceDeclarations.isEmpty)
    #expect(snapshot.first?.value == "1")
    #expect(book.namespaceURI == books.uri)
    let parsed = try XMLDocument(data: doc.serialized())
    let matches = try parsed.elements(matching: "/b:books/b:book", namespaces: ["b": books.uri])
    let copy = try #require(matches.first)
    #expect(copy[attribute: "id"] == "3")
    #expect(copy[attribute: "id", namespaceURI: meta.uri] == "2 & \"三\"")
    #expect(copy.childNodes.map(\.kind) == [.text, .cdata, .comment, .element])
    #expect(copy.childNodes.map(\.text) == ["<hello> & ", "世界 🦊 <&>", "note", "Иван"])
    #expect(copy.children.first?.namespaceURI == meta.uri)
}

@Test func retainedHandlesAfterAppend() throws {
    let element = try XMLDocument("<r>start</r>").root
    let root = try #require(element)
    let original = try #require(root.childNodes.first)
    let merged = try root.appendText(" & end")
    #expect(merged == original)
    #expect(original.text == "start & end")
    let child = try root.appendElement("item")
    #expect(original.nextSibling == child.node)
    #expect(try root.elements(matching: "./item").first?.node == child.node)
}

@Test func rejectInvalidXMLWrites() throws {
    #expect(throws: XMLError.invalidName("a:b")) { _ = try XMLDocument(root: "a:b") }
    let element = try XMLDocument("<r xmlns:p='urn:original'/>").root
    let root = try #require(element)
    #expect(throws: XMLError.invalidName("1")) { try root.appendElement("1") }
    #expect(throws: XMLError.invalidContent) { try root.appendText("x\0y") }
    #expect(throws: XMLError.invalidContent) { try root.appendComment("x--y") }
    #expect(throws: XMLError.invalidContent) { try root.appendComment("end-") }
    #expect(throws: XMLError.invalidContent) { try root.appendCDATA("]]>") }
    #expect(throws: XMLError.invalidName("xmlns")) { try root.setAttribute("xmlns", value: "urn:x") }
    #expect(throws: XMLError.invalidNamespace("urn:new")) {
        try root.setAttribute("a", value: "x", namespace: .init(prefix: "p", uri: "urn:new"))
    }
    #expect(root.childNodes.isEmpty)
    #expect(root.attributes.isEmpty)
    #expect(root.namespaceDeclarations.map(\.uri) == ["urn:original"])
}

@Test func scopedNamespaces() throws {
    let doc = try XMLDocument(root: "r", namespace: .init(prefix: "p", uri: "urn:one"))
    let element = doc.root
    let root = try #require(element)
    let nested = try root.appendElement("nested", namespace: .init(prefix: "p", uri: "urn:two"))
    try nested.setAttribute(
        "lang",
        value: "ru",
        namespace: .init(prefix: "xml", uri: "http://www.w3.org/XML/1998/namespace")
    )
    try nested.setAttribute("id", value: "x", namespace: .init(prefix: "p", uri: "urn:two"))
    try nested.setAttribute("id", value: "y")
    try nested.setAttribute("id", value: "z", namespace: .init(prefix: "p", uri: "urn:two"))
    try root.appendElement("other")
    let parsed = try XMLDocument(data: doc.serialized())
    #expect(parsed.root?.namespaceURI == "urn:one")
    #expect(parsed.root?.children.last?.namespaceURI == nil)
    let first = parsed.root?.children.first
    #expect(first?.namespaceURI == "urn:two")
    #expect(first?[attribute: "id"] == "y")
    #expect(first?[attribute: "id", namespaceURI: "urn:two"] == "z")
    #expect(first?[attribute: "lang", namespaceURI: "http://www.w3.org/XML/1998/namespace"] == "ru")
}
