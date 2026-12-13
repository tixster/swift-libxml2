import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Incremental SAX2 parser. Feed complete or partial UTF-8 sequences, then call finish().
public struct XMLPushParser: ~Copyable {
    private let state: SAXState
    private let context: xmlParserCtxtPtr
    private var finished = false

    /// Creates an incremental SAX2 parser that delivers events synchronously.
    ///
    /// - Parameters:
    ///   - onEvent: Receives each event in order. Throw to stop parsing.
    public init(onEvent: @escaping (XMLEvent) throws -> Void) throws(XMLError) {
        _ = LibXMLRuntime.initialized
        let state = SAXState(onEvent)
        var sax = SAXState.handler()
        guard let context = xmlCreatePushParserCtxt(&sax, Unmanaged.passUnretained(state).toOpaque(), nil, 0, nil)
        else { throw .allocationFailed }
        state.context = context
        xmlCtxtUseOptions(context, Int32(XML_PARSE_NONET.rawValue))
        self.state = state
        self.context = context
    }

    deinit { withExtendedLifetime(state) { xmlFreeParserCtxt(context) } }

    /// Supplies another chunk to the parser, including partial UTF-8 sequences.
    ///
    /// - Parameters:
    ///   - chunk: Borrowed bytes following the previous chunk.
    public mutating func feed(_ chunk: Span<UInt8>) throws(XMLError) {
        guard !finished else { throw .invalidStreamState }
        guard chunk.count <= Int32.max else { throw .inputTooLarge }
        guard !chunk.isEmpty else { return }
        try check(swiftXMLParseChunk(context, chunk))
    }

    /// Supplies another chunk to the parser, including partial UTF-8 sequences.
    ///
    /// - Parameters:
    ///   - data: The input bytes in document order.
    public mutating func feed(_ data: Data) throws(XMLError) { try feed(data.span) }

    /// Signals end of input and checks for incomplete XML.
    public mutating func finish() throws(XMLError) {
        guard !finished else { throw .invalidStreamState }
        finished = true
        try check(xmlParseChunk(context, nil, 0, 1))
    }

    private mutating func check(_ status: Int32) throws(XMLError) {
        if let failure = state.failure {
            finished = true
            throw failure
        }
        guard status == 0 else {
            finished = true
            if let error = xmlCtxtGetLastError(context) { throw XMLDiagnostic(error.pointee).parseError }
            throw .parse(message: "Invalid XML", line: 0, column: 0)
        }
    }
}

private final class SAXState {
    var context: xmlParserCtxtPtr?
    var failure: XMLError?
    let onEvent: (XMLEvent) throws -> Void

    init(_ onEvent: @escaping (XMLEvent) throws -> Void) { self.onEvent = onEvent }

    private static func state(_ data: UnsafeMutableRawPointer?) -> SAXState? {
        data.map { Unmanaged<SAXState>.fromOpaque($0).takeUnretainedValue() }
    }

    private func stop(_ error: XMLError) {
        guard failure == nil else { return }
        failure = error
        xmlStopParser(context)
    }

    private func emit(_ event: XMLEvent) {
        guard failure == nil else { return }
        do { try onEvent(event) } catch { stop((error as? XMLError) ?? .streamIO(String(describing: error))) }
    }

    private static func string(_ pointer: UnsafePointer<xmlChar>?) -> String? {
        pointer.map { String(cString: $0) }
    }

    private static func decode(_ bytes: Span<UInt8>) -> String {
        if #available(anyAppleOS 26.0, *), let utf8 = try? UTF8Span(validating: bytes) {
            return String(copying: utf8)
        }
        return String(decoding: XMLDocument.data(bytes), as: UTF8.self)
    }

    static func handler() -> xmlSAXHandler {
        var sax = xmlSAXHandler()
        sax.initialized = XML_SAX2_MAGIC
        sax.internalSubset = { data, _, _, _ in
            guard let state = SAXState.state(data), let context = state.context else { return }
            state.stop(
                .parse(
                    message: "DOCTYPE is disabled",
                    line: Int(xmlSAX2GetLineNumber(context)),
                    column: Int(xmlSAX2GetColumnNumber(context))
                )
            )
        }
        sax.startElementNs = { data, local, prefix, uri, nsCount, nsTable, attrCount, _, attrTable in
            guard let receiver = SAXState.state(data), let local else { return }
            let name = XMLName(
                String(cString: local),
                prefix: SAXState.string(prefix),
                namespaceURI: SAXState.string(uri)
            )
            var namespaces: [XMLNamespace] = []
            if let nsTable, nsCount > 0 {
                // SAX2 passes (prefix, URI) pairs valid for this callback only.
                let pairs = unsafe Span(_unsafeStart: nsTable, count: Int(nsCount) * 2)
                for i in stride(from: 0, to: pairs.count, by: 2) {
                    namespaces.append(
                        XMLNamespace(prefix: SAXState.string(pairs[i]), uri: SAXState.string(pairs[i + 1]) ?? "")
                    )
                }
            }
            var attributes: [XMLAttribute] = []
            if let attrTable, attrCount > 0 {
                // Each attribute is (local name, prefix, URI, value start, value end).
                let fields = unsafe Span(_unsafeStart: attrTable, count: Int(attrCount) * 5)
                for i in stride(from: 0, to: fields.count, by: 5) {
                    guard let key = SAXState.string(fields[i]), let start = fields[i + 3], let end = fields[i + 4]
                    else { continue }
                    let bytes = unsafe Span(_unsafeStart: start, count: start.distance(to: end))
                    // Without entity substitution SAX2 escapes literal ampersands in attributes.
                    let raw = SAXState.decode(bytes)
                    #if canImport(FoundationEssentials)
                        let value = raw.replacing("&#38;", with: "&")
                    #else
                        let value = raw.replacingOccurrences(of: "&#38;", with: "&")
                    #endif
                    attributes.append(
                        XMLAttribute(
                            name: key,
                            prefix: SAXState.string(fields[i + 1]),
                            namespaceURI: SAXState.string(fields[i + 2]),
                            value: value
                        )
                    )
                }
            }
            receiver.emit(.startElement(name, attributes: attributes, namespaces: namespaces))
        }
        sax.endElementNs = { data, local, prefix, uri in
            guard let local else { return }
            SAXState.state(data)?.emit(
                .endElement(
                    XMLName(String(cString: local), prefix: SAXState.string(prefix), namespaceURI: SAXState.string(uri))
                )
            )
        }
        sax.characters = { data, start, count in
            guard let start, count > 0 else { return }
            let bytes = unsafe Span(_unsafeStart: start, count: Int(count))
            SAXState.state(data)?.emit(.text(SAXState.decode(bytes)))
        }
        sax.cdataBlock = { data, start, count in
            guard let start, count >= 0 else { return }
            let bytes = unsafe Span(_unsafeStart: start, count: Int(count))
            SAXState.state(data)?.emit(.cdata(SAXState.decode(bytes)))
        }
        sax.comment = { data, value in SAXState.state(data)?.emit(.comment(SAXState.string(value) ?? "")) }
        sax.processingInstruction = { data, target, value in
            SAXState.state(data)?.emit(
                .processingInstruction(target: SAXState.string(target) ?? "", data: SAXState.string(value) ?? "")
            )
        }
        sax.serror = { data, error in
            guard let receiver = SAXState.state(data), let error, error.pointee.level != XML_ERR_WARNING,
                receiver.failure == nil
            else { return }
            receiver.failure = XMLDiagnostic(error.pointee).parseError
        }
        return sax
    }
}
