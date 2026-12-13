import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

private final class ReaderInput {
    let read: XMLReader.Input
    var failure: XMLError?
    var diagnostic: XMLDiagnostic?

    init(_ read: @escaping XMLReader.Input) { self.read = read }
}

/// A forward-only XML reader. The callback fills initialized storage and returns
/// the number of bytes written. Return zero only at the end of the stream.
public struct XMLReader: ~Copyable {
    /// Fills the borrowed buffer and returns the byte count, or zero at EOF.
    public typealias Input = (inout MutableSpan<UInt8>) throws -> Int
    fileprivate let cursor: ReaderCursor

    /// Opens a forward-only reader over a UTF-8 string.
    ///
    /// - Parameters:
    ///   - source: The input XML string.
    public init(_ source: String) throws(XMLError) {
        var text = source
        var offset = 0
        // withUTF8 also works on 32-bit watchOS where String.utf8Span is unavailable.
        try self.init(encoding: .utf8) { output in
            text.withUTF8 { Self.read($0.span, offset: &offset, into: &output) }
        }
    }

    /// The reader outlives the borrow, so it takes a snapshot of the input bytes.
    /// Use XMLPushParser.feed(_:) to parse transient chunks without this copy.
    ///
    /// - Parameters:
    ///   - bytes: The input bytes borrowed for the duration of this call.
    ///   - encoding: The input character encoding, or nil for automatic detection.
    public init(bytes: Span<UInt8>, encoding: XMLDocument.Encoding? = nil) throws(XMLError) {
        try self.init(data: XMLDocument.data(bytes), encoding: encoding)
    }

    /// Opens a reader retaining the supplied data for subsequent reads.
    ///
    /// - Parameters:
    ///   - data: The input bytes in document order.
    ///   - encoding: The input character encoding, or nil for automatic detection.
    public init(data: Data, encoding: XMLDocument.Encoding? = nil) throws(XMLError) {
        var offset = 0
        try self.init(encoding: encoding) { output in
            Self.read(data.span, offset: &offset, into: &output)
        }
    }

    private static func read(_ bytes: Span<UInt8>, offset: inout Int, into output: inout MutableSpan<UInt8>) -> Int {
        let count = min(bytes.count - offset, output.count)
        for i in 0..<count { output[i] = bytes[offset + i] }
        offset += count
        return count
    }

    /// Creates a reader that requests input as needed.
    ///
    /// - Parameters:
    ///   - encoding: The input character encoding, or nil for automatic detection.
    ///   - read: Fills the provided buffer and returns the number of bytes written. Return zero at EOF.
    public init(encoding: XMLDocument.Encoding? = nil, read: @escaping Input) throws(XMLError) {
        _ = LibXMLRuntime.initialized
        let input = ReaderInput(read)
        let opaque = Unmanaged.passUnretained(input).toOpaque()
        let callback: xmlInputReadCallback = { state, buffer, length in
            guard let state, let buffer, length > 0 else { return -1 }
            let input = Unmanaged<ReaderInput>.fromOpaque(state).takeUnretainedValue()
            guard input.failure == nil else { return -1 }
            do {
                // libxml2 lends writable, potentially uninitialized C storage.
                let count = Int(length)
                let start = UnsafeMutableRawPointer(buffer).bindMemory(to: UInt8.self, capacity: count)
                start.initialize(repeating: 0, count: count)
                var output = unsafe MutableSpan<UInt8>(_unsafeStart: start, count: count)
                let written = try input.read(&output)
                guard (0...count).contains(written) else { throw XMLError.streamIO("Invalid byte count") }
                return Int32(written)
            } catch {
                input.failure = (error as? XMLError) ?? .streamIO(String(describing: error))
                return -1
            }
        }
        let flags = Int32(XML_PARSE_NONET.rawValue)
        guard let reader = xmlReaderForIO(callback, nil, opaque, nil, encoding?.rawValue, flags) else {
            throw input.failure ?? .allocationFailed
        }
        if let failure = input.failure {
            xmlFreeTextReader(reader)
            throw failure
        }
        xmlTextReaderSetStructuredErrorHandler(
            reader,
            { state, error in
                guard let state, let error else { return }
                Unmanaged<ReaderInput>.fromOpaque(state).takeUnretainedValue().diagnostic = XMLDiagnostic(error.pointee)
            },
            opaque
        )
        self.cursor = ReaderCursor(reader: reader, input: input)
    }

    /// Reads one event from the shared cursor, or nil at end of input.
    public mutating func next() throws(XMLError) -> XMLEvent? { try cursor.next() }

    /// A single-pass view for systems without throwing Iterable support.
    public var results: Results { Results(cursor: cursor) }

    /// A shared reader cursor yielding successful events or one terminal failure.
    public struct Results: Sequence, IteratorProtocol {
        fileprivate let cursor: ReaderCursor

        /// Reads the next event or terminal failure from the shared cursor.
        public mutating func next() -> Result<XMLEvent, XMLError>? {
            do { return try cursor.next().map { .success($0) } } catch { return .failure(error) }
        }
    }
}

@available(anyAppleOS 27.0, *)
extension XMLReader: Iterable {
    /// A single-pass cursor that lends one event until its next advance.
    public struct BorrowingIterator: BorrowingIteratorProtocol, ~Copyable {
        /// The owned event yielded by this iterator.
        public typealias Element = XMLEvent
        /// The error raised when advancing the reader fails.
        public typealias Failure = XMLError
        fileprivate let cursor: ReaderCursor
        private var batch: InlineArray<1, XMLEvent> = [.text("")]

        fileprivate init(cursor: ReaderCursor) { self.cursor = cursor }

        // Each borrowed span stays valid until the iterator advances. Reading
        // just one event avoids consuming subsequent events if the loop breaks.
        /// Borrows at most one event until the next advance, preserving early loop exits.
        ///
        /// - Parameters:
        ///   - maxCount: Upper bound on the number of events to borrow.
        @_lifetime(&self)
        public mutating func nextSpan(maxCount: Int) throws(XMLError) -> Span<XMLEvent> {
            guard maxCount > 0, let event = try cursor.next() else { return Span() }
            batch[0] = event
            return batch.span
        }
    }

    /// Starts borrowing events at the current reader position.
    public func makeBorrowingIterator() -> BorrowingIterator { BorrowingIterator(cursor: cursor) }
}

// All views share one forward-only cursor and a single release of the C reader.
private final class ReaderCursor {
    private let input: ReaderInput
    private let reader: xmlTextReaderPtr
    private var pendingEnd: XMLName?
    private var finished = false
    private var reading = false

    init(reader: xmlTextReaderPtr, input: ReaderInput) {
        self.reader = reader
        self.input = input
    }

    deinit { withExtendedLifetime(input) { xmlFreeTextReader(reader) } }

    func next() throws(XMLError) -> XMLEvent? {
        // A retained Results view can reach this cursor from the input callback.
        guard !reading else { throw .streamIO("Recursive XMLReader read") }
        reading = true
        defer { reading = false }
        if let name = pendingEnd {
            pendingEnd = nil
            return .endElement(name)
        }
        while !finished {
            let status = xmlTextReaderRead(reader)
            if let failure = input.failure {
                finished = true
                throw failure
            }
            if status != 1 {
                finished = true
                if status == 0 { return nil }
                throw input.diagnostic?.parseError ?? error("Invalid XML")
            }
            switch xmlReaderTypes(rawValue: .init(truncatingIfNeeded: xmlTextReaderNodeType(reader))) {
            case XML_READER_TYPE_ELEMENT:
                let name = currentName()
                if xmlTextReaderIsEmptyElement(reader) == 1 { pendingEnd = name }
                var attributes: [XMLAttribute] = []
                var namespaces: [XMLNamespace] = []
                if xmlTextReaderMoveToFirstAttribute(reader) == 1 {
                    repeat {
                        let key = currentName()
                        if xmlTextReaderIsNamespaceDecl(reader) == 1 {
                            namespaces.append(XMLNamespace(prefix: key.prefix == nil ? nil : key.localName, uri: value))
                        } else {
                            attributes.append(
                                XMLAttribute(
                                    name: key.localName,
                                    prefix: key.prefix,
                                    namespaceURI: key.namespaceURI,
                                    value: value
                                )
                            )
                        }
                    } while xmlTextReaderMoveToNextAttribute(reader) == 1
                    xmlTextReaderMoveToElement(reader)
                }
                return .startElement(name, attributes: attributes, namespaces: namespaces)
            case XML_READER_TYPE_END_ELEMENT: return .endElement(currentName())
            case XML_READER_TYPE_TEXT, XML_READER_TYPE_WHITESPACE, XML_READER_TYPE_SIGNIFICANT_WHITESPACE:
                return .text(value)
            case XML_READER_TYPE_CDATA: return .cdata(value)
            case XML_READER_TYPE_COMMENT: return .comment(value)
            case XML_READER_TYPE_PROCESSING_INSTRUCTION:
                return .processingInstruction(target: currentName().localName, data: value)
            case XML_READER_TYPE_DOCUMENT_TYPE, XML_READER_TYPE_ENTITY_REFERENCE:
                finished = true
                throw error("DOCTYPE and entity references are disabled for streaming")
            default: continue
            }
        }
        return nil
    }

    private func currentName() -> XMLName {
        XMLName(
            xmlTextReaderConstLocalName(reader).map { String(cString: $0) } ?? "",
            prefix: xmlTextReaderConstPrefix(reader).map { String(cString: $0) },
            namespaceURI: xmlTextReaderConstNamespaceUri(reader).map { String(cString: $0) }
        )
    }

    private var value: String { xmlTextReaderConstValue(reader).map { String(cString: $0) } ?? "" }

    private func error(_ message: String) -> XMLError {
        .parse(
            message: message,
            line: Int(xmlTextReaderGetParserLineNumber(reader)),
            column: Int(xmlTextReaderGetParserColumnNumber(reader))
        )
    }
}
