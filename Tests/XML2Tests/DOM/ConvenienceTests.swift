import Testing
import XML2

@Test func htmlLookupAndOutput() throws {
    let doc = try XMLDocument(
        """
        <html><body><DIV ID="a" CLASS="big\tcard">до <b>текст</b><!--x--> после<br></DIV>
        <div class="cardinal"></div><p class="card">2</p></body></html>
        """,
        format: .html
    )
    let match = doc.descendantElements.first(withID: "a")
    let div = try #require(match)
    #expect(div.ownText == "до  после")
    #expect(div.text == "до текст после")
    #expect(div.hasClass("big"))
    #expect(!div.hasClass("Card"))
    #expect(!div.hasClass("big card"))
    #expect(!div.hasClass(""))
    let names = doc.descendantElements.withClass("card").map(\.name)
    #expect(Array(names) == ["div", "p"])
    #expect(try div.serializedString().contains("<br>"))
    let output = try doc.serializedString()
    #expect(output.contains("текст"))
    #expect(output.contains("<br>"))
}

@Test func buildReadAndSerialize() throws {
    let doc = try XMLDocument(root: "library")
    let candidate = doc.root
    let root = try #require(candidate)
    let book = try root.appendElement("book") { book in
        try book.appendElement("title", text: "A & <B>", attributes: ["id": "42", "active": "true"])
        try book.appendElement("price", text: "1.25")
        try book.appendCDATA(" own")
    }
    let title = try #require(book[child: "title"])
    #expect(title.attribute("id", as: Int.self) == 42)
    #expect(title.attribute("active", as: Bool.self) == true)
    #expect(title.attribute("missing", as: Int.self) == nil)
    #expect(book.childValue("price", as: Double.self) == 1.25)
    #expect(book.childValue("title", as: Int.self) == nil)
    #expect(book.ownText == " own")
    #expect(try title.node.serializedString().contains("A &amp; &lt;B&gt;"))
    let xml = try doc.xmlString(options: [.omitDeclaration, .prettyPrinted])
    #expect(!xml.contains("<?xml"))
    let parsed = try XMLDocument(xml)
    #expect(parsed.firstDescendant(named: "title")?.text == "A & <B>")
    #expect(root.descendants(named: "title").count == 1)
    #expect(book.firstDescendant(named: "book") == nil)
}

@Test func failedElementCreation() throws {
    let doc = try XMLDocument(root: "root")
    let candidate = doc.root
    let root = try #require(candidate)
    #expect(throws: XMLError.invalidContent) { try root.appendElement("a", text: "\0") }
    #expect(throws: XMLError.invalidName("xmlns")) {
        try root.appendElement("a", text: "ok", attributes: ["id": "1", "xmlns": "bad"])
    }
    #expect(root.children.isEmpty)
    #expect(throws: XMLError.invalidContent) {
        try root.appendElement("b") { child in try child.appendText("\0") }
    }
    #expect(root.children.map(\.name) == ["b"])
}

@Test func namespaceAndTypedQueries() throws {
    let doc = try XMLDocument("<r xmlns:q='urn:q'><q:a q:id='5'><q:n>7</q:n></q:a><a/></r>")
    let ns = ["x": "urn:q"]
    let match = try doc.firstElement(matching: "//x:a", namespaces: ns)
    let a = try #require(match)
    #expect(a.attribute("id", namespaceURI: "urn:q", as: Int.self) == 5)
    #expect(a.childValue("n", namespaceURI: "urn:q", as: Int.self) == 7)
    #expect(doc.descendants(named: "a", namespaceURI: "urn:q").first?.node == a.node)
    #expect(try a.firstElement(matching: "@* | *")?.name == "n")
    #expect(try a.firstElement(matching: "./missing") == nil)
    #expect(try a.xpathString("string(x:n)", namespaces: ns) == "7")
    #expect(try a.xpathBool("boolean(@*)"))
    let count = try doc.xpathNumber("count(//x:a)", namespaces: ns)
    #expect(count == 1)
    #expect(throws: XMLError.expectedNodeSet) { try a.firstElement(matching: "1") }
    #expect(throws: XMLError.expectedXPathString) { try a.xpathString(".") }
    #expect(throws: XMLError.expectedXPathNumber) { try a.xpathNumber("true()") }
    #expect(throws: XMLError.expectedXPathBoolean) { try a.xpathBool("0") }
}

@Test func scopedWriter() throws {
    var writer = try XMLWriter()
    try writer.element("root") { writer in
        try writer.element("a", text: "<&")
        do {
            try writer.element("b") { writer in
                try writer.startElement("nested")
                try writer.writeText("\0")
            }
            Issue.record("Expected invalid text")
        } catch XMLError.invalidContent {}
        do {
            try writer.endElement()
            Issue.record("Closed the managed root")
        } catch XMLError.invalidStreamState {}
        try writer.element("c", text: "ok", namespace: .init(uri: "urn:c"))
    }
    let doc = try XMLDocument(data: writer.finish())
    #expect(doc.root?.children.map(\.name) == ["a", "b", "c"])
    #expect(doc.root?[child: "a"]?.text == "<&")
    #expect(doc.root?[child: "c", namespaceURI: "urn:c"]?.text == "ok")
}
