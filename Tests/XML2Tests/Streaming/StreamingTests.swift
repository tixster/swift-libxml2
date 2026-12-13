import XML2
import Testing

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private let sample =
    "<?demo ok?><r xmlns='urn:r' xmlns:p='urn:p'><p:a p:id='é &amp; 🦊'/>мир🦊<![CDATA[<3>]]><!--end--></r>"

private func events(_ source: String) throws -> [XMLEvent] {
    var reader = try XMLReader(source)
    var result: [XMLEvent] = []
    while let event = try reader.next() { result.append(event) }
    return result
}

private func coalesced(_ events: [XMLEvent]) -> [XMLEvent] {
    var result: [XMLEvent] = []
    for event in events {
        if case let .text(value) = event, case let .text(prefix) = result.last {
            result[result.count - 1] = .text(prefix + value)
        } else {
            result.append(event)
        }
    }
    return result
}

@Test func pullAndPush() throws {
    let expected = try events(sample)
    #expect(expected.count == 8)
    #expect(expected.contains(.text("мир🦊")))
    #expect(expected.contains(.endElement(XMLName("a", prefix: "p", namespaceURI: "urn:p"))))
    var actual: [XMLEvent] = []
    var parser = try XMLPushParser { actual.append($0) }
    let bytes = Data(sample.utf8)
    for i in bytes.indices {
        try parser.feed(bytes.span.extracting(i..<(i + 1)))
    }
    try parser.finish()
    #expect(coalesced(actual) == expected)
    #expect(throws: XMLError.invalidStreamState) { try parser.finish() }
}

@Test func streamRoundTrip() throws {
    var reader = try XMLReader(sample)
    var writer = try XMLWriter()
    while let event = try reader.next() { try writer.write(event) }
    let output = try writer.finish()
    #expect(try events(String(decoding: output, as: UTF8.self)) == events(sample))
}

@Test func streamEncodingAndState() throws {
    var writer = try XMLWriter(encoding: .isoLatin1)
    try writer.startElement("r")
    try writer.writeAttribute("key", value: "<&")
    try writer.writeText("é & <")
    #expect(throws: XMLError.invalidStreamState) { try writer.writeAttribute("late", value: "") }
    #expect(throws: XMLError.invalidStreamState) { _ = try writer.finish() }
    try writer.endElement()
    let bytes = try writer.finish()
    let doc = try XML2::XMLDocument(data: bytes)
    #expect(doc.root?.text == "é & <")
    #expect(doc.root?[attribute: "key"] == "<&")
    #expect(throws: XMLError.invalidStreamState) { try writer.endElement() }
}

@Test func incrementalOutputAndInput() throws {
    var sizes: [Int] = []
    var writer = try XMLWriter { sizes.append($0.count) }
    try writer.startElement("r")
    for _ in 0..<10000 {
        try writer.startElement("a")
        try writer.writeText("hello")
        try writer.endElement()
    }
    #expect(sizes.count > 1)
    try writer.endElement()
    let remaining = try writer.finish()
    #expect(remaining.isEmpty)
    #expect(sizes.reduce(0, +) > 120000)
    #expect(sizes.allSatisfy { $0 < 20000 })

    var index = -1
    var reader = try XMLReader { output in
        if index > 10000 { return 0 }
        let piece = index == -1 ? "<r>" : (index == 10000 ? "</r>" : "<a/>")
        for (i, byte) in piece.utf8.enumerated() { output[i] = byte }
        index += 1
        return piece.utf8.count
    }
    _ = try reader.next()
    #expect(index < 10000)
    var count = 0
    while let event = try reader.next() {
        if case .startElement = event { count += 1 }
    }
    #expect(count == 10000)
}

@Test func callbackFailures() throws {
    let failure = XMLError.streamIO("closed")
    #expect(throws: failure) {
        var reader = try XMLReader { _ in throw failure }
        _ = try reader.next()
    }
    var writer = try XMLWriter { _ in throw failure }
    try writer.startElement("r")
    try writer.endElement()
    #expect(throws: failure) { _ = try writer.finish() }

    var parser = try XMLPushParser { _ in throw failure }
    #expect(throws: failure) { try parser.feed(Data("<root/>".utf8)) }
    #expect(throws: XMLError.invalidStreamState) { try parser.finish() }
}

@Test(arguments: ["<r>", "<a></b>", "<!DOCTYPE r><r/>"])
func malformedStreams(_ source: String) {
    #expect(throws: XMLError.self) { _ = try events(source) }
    #expect(throws: XMLError.self) {
        var parser = try XMLPushParser { _ in }
        try parser.feed(Data(source.utf8))
        try parser.finish()
    }
}

@Test func asyncEvents() async throws {
    let chunks = AsyncStream<Data> { continuation in
        continuation.yield(Data())
        for byte in sample.utf8 { continuation.yield(Data([byte])) }
        continuation.finish()
    }
    var actual: [XMLEvent] = []
    for try await event in XMLAsyncEvents(chunks) { actual.append(event) }
    #expect(try coalesced(actual) == events(sample))
}

private actor ChunkSource {
    var count = 0

    func next() -> Data? {
        count += 1
        switch count {
        case 1: return Data("<root><a/>".utf8)
        case 2: return Data("</root>".utf8)
        default: return nil
        }
    }
}

@Test func earlyExitDoesNotPrefetch() async throws {
    let source = ChunkSource()
    let stream = AsyncStream<Data>(unfolding: { await source.next() })
    for try await event in XMLAsyncEvents(stream) {
        #expect(event == .startElement(XMLName("root"), attributes: [], namespaces: []))
        break
    }
    #expect(await source.count == 1)
}

@Test func cancellingWithPendingEvents() async throws {
    let source = ChunkSource()
    let task = Task {
        let stream = AsyncStream<Data>(unfolding: { await source.next() })
        let iterator = XMLAsyncEvents(stream).makeAsyncIterator()
        _ = try await iterator.next()
        withUnsafeCurrentTask { $0?.cancel() }
        _ = try await iterator.next()
    }
    do {
        try await task.value
        Issue.record("Cancellation was ignored")
    } catch is CancellationError {
        #expect(await source.count == 1)
    }
}

@Test func upstreamError() async throws {
    let stream = AsyncThrowingStream<Data, any Error> { continuation in
        continuation.yield(Data("<r>".utf8))
        continuation.finish(throwing: XMLError.streamIO("source"))
    }
    do {
        for try await _ in XMLAsyncEvents(stream) {}
        Issue.record("Input failure was ignored")
    } catch let error as XMLError {
        #expect(error == .streamIO("source"))
    }
}

@Test func shortReadsAndEscaping() throws {
    let source = "<r a='&amp;#38; &amp; &#38; &#x26; &quot; &lt;'>é🦊</r>"
    let bytes = Data(source.utf8)
    var offset = 0
    var reader = try XMLReader { output in
        guard offset < bytes.count else { return 0 }
        output[0] = bytes[offset]
        offset += 1
        return 1
    }
    var pull: [XMLEvent] = []
    while let event = try reader.next() { pull.append(event) }
    var push: [XMLEvent] = []
    var parser = try XMLPushParser { push.append($0) }
    try parser.feed(bytes)
    try parser.finish()
    #expect(coalesced(push) == pull)
    #expect(pull.contains(.text("é🦊")))
}

@Test func writerNamespacesAndSpanReader() throws {
    let ns = XMLNamespace(prefix: "t", uri: "urn:test")
    var writer = try XMLWriter()
    try writer.startElement("r", namespace: ns)
    try writer.writeAttribute("key", value: "1", namespace: ns)
    try writer.writeAttribute("key", value: "2")
    #expect(throws: XMLError.invalidName("key")) { try writer.writeAttribute("key", value: "3", namespace: ns) }
    try writer.endElement()
    let data = try writer.finish()
    var reader = try XMLReader(bytes: data.span)
    guard case let .startElement(name, attributes, declarations) = try reader.next() else {
        Issue.record("Missing start tag")
        return
    }
    #expect(name.prefix == "t")
    #expect(attributes.map(\.namespaceURI) == ["urn:test", nil])
    #expect(declarations == [ns])
}

@Test @MainActor func asyncEventsFromActor() async throws {
    let stream = AsyncStream<Data> { continuation in
        continuation.yield(Data("<root/>".utf8))
        continuation.finish()
    }
    var count = 0
    for try await _ in XMLAsyncEvents(stream) { count += 1 }
    #expect(count == 2)
}
