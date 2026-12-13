#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif
import XML2
import Testing

// Foundation also defines XMLDocument on Apple platforms.
private typealias Document = XML2::XMLDocument

@Test func htmlRecovery() throws {
    let doc = try Document("<p>one<p>two", format: .html)
    #expect(try doc.elements(matching: "//p").map(\.text) == ["one", "two"])
    #expect(try !doc.serialized().isEmpty)
}

@Test(arguments: ["", "<root>\n</wrong>", "<unfinished>", "<r/>\0<other/>"])
func malformedXML(source: String) {
    do {
        _ = try Document(source)
        Issue.record("Accepted malformed XML")
    } catch {
        guard case let .parse(message, line, _) = error else {
            Issue.record("Unexpected error \(error)")
            return
        }
        #expect(!message.isEmpty)
        #expect(line > 0)
    }
}

@Test
func borrowedInput() throws {
    let bytes = ContiguousArray("<root>ok</root>".utf8)
    let doc = try Document(bytes: bytes.span)
    #expect(doc.root?.text == "ok")
}

@Test func boundedInput() throws {
    let bytes = ContiguousArray("!<r>é</r>!".utf8)
    let doc = try Document(bytes: bytes.span.extracting(1..<(bytes.count - 1)))
    #expect(doc.root?.text == "é")
    #expect(throws: XMLError.self) { _ = try Document(bytes: bytes.span.extracting(0..<0)) }
}
