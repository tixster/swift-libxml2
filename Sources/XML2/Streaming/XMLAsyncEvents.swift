#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

private final class EventBatch {
    var events: [XMLEvent] = []
}

/// Pull-driven SAX2 events. Retains the current input chunk and at most one
/// batch of callbacks. No producer task or unbounded AsyncStream is created.
public struct XMLAsyncEvents<Source: AsyncSequence>: AsyncSequence where Source.Element == Data {
    /// The owned event yielded by this iterator.
    public typealias Element = XMLEvent
    private let source: Source

    /// Creates a pull-driven parser over asynchronous byte chunks.
    ///
    /// - Parameters:
    ///   - source: The asynchronous sequence of Data chunks in input order.
    public init(_ source: Source) { self.source = source }

    /// Creates an iterator with its own incremental parser.
    public func makeAsyncIterator() -> Iterator { Iterator(source.makeAsyncIterator()) }

    /// An independent cursor over this sequence.
    public final class Iterator: AsyncIteratorProtocol {
        private var input: Source.AsyncIterator
        private var parser: XMLPushParser?
        private let batch = EventBatch()
        private var index = 0
        private var chunk = Data()
        private var offset = 0
        private var done = false

        fileprivate init(_ input: Source.AsyncIterator) { self.input = input }

        /// Awaits the next parsed event and propagates cancellation and upstream errors.
        @concurrent public func next() async throws -> XMLEvent? {
            do {
                try Task.checkCancellation()
                while index == batch.events.count {
                    batch.events.removeAll(keepingCapacity: true)
                    index = 0
                    if done { return nil }
                    if parser == nil {
                        let batch = self.batch
                        parser = try XMLPushParser { batch.events.append($0) }
                    }
                    if offset == chunk.count {
                        chunk = Data()
                        offset = 0
                        let next = try await input.next()
                        try Task.checkCancellation()
                        guard let next else {
                            done = true
                            try parser?.finish()
                            parser = nil
                            continue
                        }
                        chunk = next
                    }
                    let end = offset + Swift.min(4096, chunk.count - offset)
                    try parser?.feed(chunk.span.extracting(offset..<end))
                    offset = end
                    try Task.checkCancellation()
                }
                defer { index += 1 }
                return batch.events[index]
            } catch {
                done = true
                parser = nil
                chunk = Data()
                batch.events.removeAll()
                index = 0
                throw error
            }
        }
    }
}

// Only the upstream sequence is stored. Each iterator owns independent parser state.
extension XMLAsyncEvents: Sendable where Source: Sendable {}
