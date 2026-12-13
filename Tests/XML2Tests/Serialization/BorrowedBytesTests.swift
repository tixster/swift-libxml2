import Testing
import XML2

@Test func borrowedSerialization() throws {
    let doc = try XMLDocument("<r><a>🦊</a></r>")
    let copy = try doc.withSerializedBytes { bytes throws(XMLError) in
        try XMLDocument(bytes: bytes)
    }
    #expect(copy.root?.text == "🦊")
    let node = try #require(doc.root?.childElements.first?.node)
    let count = try node.withSerializedBytes { $0.count }
    #expect(count == "<a>🦊</a>".utf8.count)
    var events = [XMLEvent]()
    var parser = try XMLPushParser { events.append($0) }
    try doc.withSerializedBytes { bytes throws(XMLError) in try parser.feed(bytes) }
    try parser.finish()
    #expect(events.contains(.text("🦊")))
}
