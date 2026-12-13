import XML2
import Testing

@Test func xpathValues() throws {
    let doc = try XMLDocument("<r><n>2</n><n>3</n></r>")
    #expect(try doc.xpath("/") == .nodes([.document]))
    #expect(try doc.xpath("sum(/r/n)") == .number(5))
    #expect(try doc.xpath("string(/r/n[last()])") == .string("3"))
    #expect(try doc.xpath("boolean(/r/missing)") == .boolean(false))
    #expect(try doc.xpath("/r/missing") == .nodes([]))
    let origin = doc.root
    let r = try #require(origin)
    let context = try r.xpathContext()
    #expect(try context.evaluate("n[position()=last()]").elements().first?.text == "3")
    #expect(try context.evaluate("name(.)") == .string("r"))
    #expect(try context.evaluate("position()") == .number(1))
    #expect(try context.evaluate("last()") == .number(1))
}

@Test func xpathSnapshotsAndLiveNodes() throws {
    let result = try XMLDocument("<r xmlns:p='urn:t' p:key='one &amp; two'>text<!--note--></r>")
        .xpath("/r | /r/@* | /r/text() | /r/comment() | /r/namespace::*")
    guard case .nodes(let items) = result else {
        Issue.record("Expected nodes")
        return
    }
    let root = try #require(items.compactMap(\.element).first)
    try root.setAttribute("key", value: "edited", namespace: .init(prefix: "p", uri: "urn:t"))
    #expect(items.contains(.namespace(XMLNamespace(prefix: "p", uri: "urn:t"))))
    let attributes = items.compactMap { item -> XMLAttribute? in
        if case .attribute(let value) = item { return value }
        return nil
    }
    #expect(attributes.map(\.value) == ["one & two"])
    #expect(attributes.first?.namespaceURI == "urn:t")
    #expect(root[attribute: "key", namespaceURI: "urn:t"] == "edited")
    #expect(items.contains(.node(root.childNodes[0])))
    #expect(items.contains(.node(root.childNodes[1])))
}

@Test func reusableXPath() throws {
    let query = try XPathExpression("count(//p:item[@price >= $min and $active])")
    for (uri, count) in [("urn:one", 1), ("urn:two", 2)] {
        let xml = "<r xmlns='\(uri)'>" + String(repeating: "<item price='10'/>", count: count) + "</r>"
        var context = try XMLDocument(xml).xpathContext(namespaces: ["p": uri])
        try context.setVariable("active", to: .boolean(true))
        try context.setVariable("min", to: .number(10))
        #expect(try context.evaluate(query) == .number(Double(count)))
        try context.setVariable("min", to: .number(11))
        #expect(try context.evaluate(query) == .number(0))
        try context.removeVariable("min")
        #expect(throws: XMLError.invalidXPath(query.source)) { try context.evaluate(query) }
        try context.setVariable("min", to: .number(0))
        #expect(try context.evaluate(query) == .number(Double(count)))
    }
}

@Test func xpathVariables() throws {
    let doc = try XMLDocument("<r><a>O'Reilly</a><a>other</a></r>")
    var context = try doc.xpathContext(namespaces: ["v": "urn:var"])
    try context.setVariable("name", to: .string("O'Reilly"), namespaceURI: "urn:var")
    let matches = try context.evaluate("//a[.=$v:name]").elements()
    #expect(matches.count == 1)
    try context.setVariable("selection", nodes: matches.map(\.node))
    #expect(try context.evaluate("string($selection)") == .string("O'Reilly"))
    let foreign = try XMLDocument("<foreign/>").childNodes
    #expect(throws: XMLError.invalidXPathVariable("selection")) {
        try context.setVariable("selection", nodes: foreign)
    }
    #expect(throws: XMLError.invalidXPathVariable("bad:name")) {
        try context.setVariable("bad:name", to: .boolean(true))
    }
    #expect(throws: XMLError.invalidXPathVariable("x")) {
        try context.setVariable("x", to: .string("a\0b"))
    }
    #expect(throws: XMLError.invalidXPath("//*[")) { _ = try XPathExpression("//*[") }
}

@Test func xpathExtensions() throws {
    let expression = try XPathExpression("f:join('a', 'b')")
    for uri in ["urn:one", "urn:two"] {
        var context = try XMLDocument("<r/>").xpathContext(namespaces: ["f": uri])
        try context.registerFunction("join", namespaceURI: uri) { args in
            guard args.count == 2, case let .string(a) = args[0], case let .string(b) = args[1] else {
                throw XMLError.invalidContent
            }
            return .string(uri + a + b)
        }
        #expect(try context.evaluate(expression) == .string(uri + "ab"))
        #expect(try context.evaluate(expression) == .string(uri + "ab"))
        #expect(throws: XMLError.invalidXPathFunction("join")) { try context.evaluate("f:join(1)") }
        #expect(throws: XMLError.invalidXPathFunction("join")) { try context.evaluate("f:join(/r, 'x')") }
        try context.registerFunction("join", namespaceURI: uri) { _ in .number(42) }
        #expect(try context.evaluate(expression) == .number(42))
    }
}
