import Testing
import XML2

@Test func xmlPattern() throws {
    let doc = try XMLDocument("<items xmlns='urn:items'><book/><other/></items>")
    let pattern = try XMLPattern("p:items/p:book", namespaces: ["p": "urn:items"])
    let items = try doc.elements(matching: "/*/*")
    #expect(try pattern.matches(items[0]))
    #expect(try !pattern.matches(items[1]))
    #expect(throws: XMLError.invalidNamespace("")) { _ = try XMLPattern("book", namespaces: ["": "urn:x"]) }
}

@Test func xmlRegularExpression() throws {
    let regex = try XMLRegularExpression(#"\p{L}+[0-9]{2}"#)
    #expect(try regex.matches("Книга42"))
    #expect(try !regex.matches("Книга42a"))
    #expect(throws: XMLError.invalidContent) { try regex.matches("a\0") }
}

@Test func streamingPattern() throws {
    let pattern = try XMLPattern("/items/p:book", namespaces: ["p": "urn:books"])
    var stream = try pattern.stream()
    let reader = try XMLReader(
        """
        <items xmlns:b="urn:books"><b:book/><book/><n><b:book/></n><b:book>text</b:book></items><!--end-->
        """
    )
    var count = 0
    for result in reader.results {
        if try stream.push(result.get()) { count += 1 }
    }
    #expect(count == 2)
    do {
        _ = try stream.push(.endElement(XMLName("extra")))
        Issue.record("Expected unbalanced event rejection")
    } catch { #expect(error == .invalidStreamState) }
}

@Test func progressiveTokens() throws {
    let grammar = try XMLAutomata(
        accepting: [3],
        transitions: [
            .init(from: 0, to: 1, token: "book"),
            .init(from: 1, to: 2),
            .init(from: 2, to: 3, token: "chapter"),
            .init(from: 3, to: 3, token: "chapter"),
        ]
    )
    var good = try grammar.makeMatcher()
    var bad = try grammar.makeMatcher()
    let prefix = try good.push("book")
    #expect(prefix == .incomplete)
    let invalid = try bad.push("chapter")
    #expect(invalid == .rejected)
    let rejected = try bad.finish()
    #expect(!rejected)
    for _ in 0..<2 {
        let status = try good.push("chapter")
        #expect(status == .accepting)
    }
    let accepted = try good.finish()
    #expect(accepted)
    do {
        _ = try good.finish()
        Issue.record("Expected closed matcher")
    } catch { #expect(error == .invalidStreamState) }
    var empty = try grammar.makeMatcher()
    let incomplete = try empty.finish()
    #expect(!incomplete)
}

@Test func automataLifetime() throws {
    func make() throws -> XMLAutomata.Matcher {
        let grammar = try XMLAutomata(accepting: [0], transitions: [.init(from: 0, to: 0, token: "item")])
        return try grammar.makeMatcher()
    }
    var matcher = try make()
    let accepted = try matcher.finish()
    #expect(accepted)
    #expect(throws: XMLError.invalidAutomata) { _ = try XMLAutomata(accepting: [1], transitions: []) }
    #expect(throws: XMLError.invalidContent) {
        _ = try XMLAutomata(accepting: [1], transitions: [.init(from: 0, to: 1, token: "bad\0")])
    }
}
