import Testing
import XML2

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

@Test func sendableEvents() async throws {
    func requireSendable<T: Sendable>(_ value: T) -> T { value }
    let source = AsyncStream<Data> { continuation in
        continuation.yield(Data("<r>ok</r>".utf8))
        continuation.finish()
    }
    let sequence = requireSendable(XMLAsyncEvents(source))
    let task = Task.detached {
        var events = [XMLEvent]()
        for try await event in sequence { events.append(event) }
        return events
    }
    let result = try await task.value
    #expect(
        result == [.startElement(XMLName("r"), attributes: [], namespaces: []), .text("ok"), .endElement(XMLName("r"))]
    )
}
