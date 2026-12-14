import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// A forward-only XML writer. Supply a sink for incremental output, or use
/// finish() to collect the document in memory.
public struct XMLWriter: ~Copyable {
    /// Consumes serialized bytes synchronously before the buffer is reused.
    public typealias Output = (Span<UInt8>) throws -> Void
    private let writer: xmlTextWriterPtr
    private let buffer: xmlBufferPtr
    private let sink: Output?
    private var stack: [(name: XMLName, bindings: [[UInt8]: String])] = []
    private struct AttributeKey: Hashable {
        let local: [UInt8]
        let uri: [UInt8]?
    }
    private var attributes: Set<AttributeKey> = []
    private var acceptingAttributes = false
    private var started = false
    private var closed = false
    private var scopedDepth = 0

    /// Starts an XML document with buffered output or a streaming sink.
    ///
    /// - Parameters:
    ///   - encoding: The character encoding for the output bytes.
    ///   - prettyPrinted: Whether to indent the generated markup.
    ///   - write: An optional sink for borrowed chunks. Omit it to collect Data in memory.
    public init(
        encoding: XMLDocument.Encoding = .utf8,
        prettyPrinted: Bool = false,
        write: Output? = nil
    ) throws(XMLError) {
        _ = LibXMLRuntime.initialized
        guard let buffer = xmlBufferCreate() else { throw .allocationFailed }
        guard let writer = xmlNewTextWriterMemory(buffer, 0) else {
            xmlBufferFree(buffer)
            throw .allocationFailed
        }
        guard xmlTextWriterSetIndent(writer, prettyPrinted ? 1 : 0) >= 0,
            xmlTextWriterStartDocument(writer, nil, encoding.rawValue, nil) >= 0
        else {
            xmlFreeTextWriter(writer)
            xmlBufferFree(buffer)
            throw .serializationFailed
        }
        self.buffer = buffer
        self.writer = writer
        self.sink = write
    }

    deinit {
        xmlFreeTextWriter(writer)
        xmlBufferFree(buffer)
    }

    /// Opens an element and allows attributes until content starts.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - namespace: The namespace binding for the new name.
    public mutating func startElement(_ name: String, namespace: XMLNamespace? = nil) throws(XMLError) {
        try begin(
            XMLName(name, prefix: namespace?.prefix, namespaceURI: namespace?.uri),
            declarations: namespace.map { [$0] } ?? []
        )
    }

    private func binding(for prefix: String) -> String? {
        if prefix == "xml" { return "http://www.w3.org/XML/1998/namespace" }
        let key = Array(prefix.utf8)
        for frame in stack.reversed() {
            if let uri = frame.bindings[key] { return uri }
        }
        return nil
    }

    private mutating func begin(_ name: XMLName, declarations: [XMLNamespace]) throws(XMLError) {
        guard !closed, !started || !stack.isEmpty else { throw .invalidStreamState }
        try validateName(name.localName)
        var bindings: [[UInt8]: String] = [:]
        for ns in declarations {
            if ns.prefix != nil || !ns.uri.isEmpty { try ns.validate() }
            guard bindings.updateValue(ns.uri, forKey: Array((ns.prefix ?? "").utf8)) == nil else {
                throw .invalidNamespace(ns.uri)
            }
        }
        if let prefix = name.prefix {
            try validateName(prefix)
            let bound = bindings[Array(prefix.utf8)] ?? binding(for: prefix)
            guard let uri = name.namespaceURI, bound?.utf8.elementsEqual(uri.utf8) == true else {
                throw .invalidNamespace(prefix)
            }
        } else if let uri = name.namespaceURI, (bindings[[]] ?? binding(for: ""))?.utf8.elementsEqual(uri.utf8) != true {
            throw .invalidNamespace(uri)
        }
        let qualified = name.prefix.map { $0 + ":" + name.localName } ?? name.localName
        try check(xmlTextWriterStartElement(writer, qualified))
        started = true
        acceptingAttributes = true
        attributes.removeAll(keepingCapacity: true)
        stack.append((name, bindings))
        for ns in declarations {
            let key = ns.prefix.map { "xmlns:" + $0 } ?? "xmlns"
            try check(xmlTextWriterWriteAttribute(writer, key, ns.uri))
        }
        try drainIfNeeded()
    }

    /// Writes an attribute on the current opening tag.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - value: The literal value to write.
    ///   - namespace: The namespace binding for the new name.
    public mutating func writeAttribute(
        _ name: String,
        value: String,
        namespace: XMLNamespace? = nil
    ) throws(XMLError) {
        guard !closed, acceptingAttributes else { throw .invalidStreamState }
        try validateName(name)
        try validateContent(value)
        let key = AttributeKey(local: Array(name.utf8), uri: namespace.map { Array($0.uri.utf8) })
        guard !attributes.contains(key) else { throw .invalidName(name) }
        var qualified = name
        if let namespace {
            try namespace.validate()
            guard let prefix = namespace.prefix else { throw .invalidNamespace(namespace.uri) }
            if let bound = binding(for: prefix) {
                guard bound.utf8.elementsEqual(namespace.uri.utf8) else { throw .invalidNamespace(namespace.uri) }
            } else if prefix != "xml" {
                try check(xmlTextWriterWriteAttribute(writer, "xmlns:" + prefix, namespace.uri))
                stack[stack.count - 1].bindings[Array(prefix.utf8)] = namespace.uri
            }
            qualified = prefix + ":" + name
        } else if name == "xmlns" {
            throw .invalidName(name)
        }
        attributes.insert(key)
        try check(xmlTextWriterWriteAttribute(writer, qualified, value))
        try drainIfNeeded()
    }

    /// Writes character data with XML escaping.
    ///
    /// - Parameters:
    ///   - text: The literal content without markup delimiters.
    public mutating func writeText(_ text: String) throws(XMLError) { try write(.text(text)) }

    /// Replay events in order, preserving namespace declarations from the input.
    ///
    /// - Parameters:
    ///   - event: The next XML event in document order.
    public mutating func write(_ event: XMLEvent) throws(XMLError) {
        guard !closed else { throw .invalidStreamState }
        switch event {
        case let .startElement(name, attributes, namespaces):
            try begin(name, declarations: namespaces)
            for item in attributes {
                let namespace = item.namespaceURI.map { XMLNamespace(prefix: item.prefix, uri: $0) }
                try writeAttribute(item.name, value: item.value, namespace: namespace)
            }
            return
        case .endElement(let name):
            guard let opening = stack.last?.name,
                opening.localName.utf8.elementsEqual(name.localName.utf8),
                opening.prefix.map({ Array($0.utf8) }) == name.prefix.map({ Array($0.utf8) }),
                opening.namespaceURI.map({ Array($0.utf8) }) == name.namespaceURI.map({ Array($0.utf8) })
            else { throw .invalidStreamState }
            return try endElement()
        case .text(let text):
            guard !stack.isEmpty else { throw .invalidStreamState }
            try validateContent(text)
            try check(xmlTextWriterWriteString(writer, text))
        case .cdata(let text):
            guard !stack.isEmpty else { throw .invalidStreamState }
            try validateContent(text)
            guard !containsXMLDelimiter(text, "]]>") else { throw .invalidContent }
            try check(xmlTextWriterWriteCDATA(writer, text))
        case .comment(let text):
            try validateContent(text)
            guard !containsXMLDelimiter(text, "--"), text.utf8.last != 45 else { throw .invalidContent }
            try check(xmlTextWriterWriteComment(writer, text))
        case let .processingInstruction(target, data):
            try validateProcessingInstruction(target, data: data)
            try check(xmlTextWriterWritePI(writer, target, data))
        }
        acceptingAttributes = false
        try drainIfNeeded()
    }

    /// Writes a complete element containing escaped character data.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - text: Literal text to escape when writing the element.
    ///   - namespace: The namespace binding for this element.
    public mutating func element(_ name: String, text: String, namespace: XMLNamespace? = nil) throws(XMLError) {
        try validateContent(text)
        try startElement(name, namespace: namespace)
        try writeText(text)
        try endElement()
    }

    /// Closes the element on exit, including when the body throws. Output cannot be rolled back.
    /// Manually opened descendants must be balanced before the body returns.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - namespace: The namespace binding for this element.
    ///   - body: Writes attributes and content inside the managed element.
    public mutating func element(
        _ name: String,
        namespace: XMLNamespace? = nil,
        _ body: (inout XMLWriter) throws -> Void
    ) throws {
        try startElement(name, namespace: namespace)
        let previous = scopedDepth
        let depth = stack.count
        scopedDepth = depth
        do {
            try body(&self)
            guard stack.count == depth else { throw XMLError.invalidStreamState }
        } catch {
            scopedDepth = previous
            while !closed, stack.count >= depth {
                try endElement()
            }
            throw error
        }
        scopedDepth = previous
        try endElement()
    }

    /// Closes the innermost manually opened element.
    public mutating func endElement() throws(XMLError) {
        guard !closed, stack.count > scopedDepth else { throw .invalidStreamState }
        try check(xmlTextWriterEndElement(writer))
        stack.removeLast()
        acceptingAttributes = false
        try drainIfNeeded()
    }

    /// All elements must be closed. With a sink the bytes have already been delivered.
    @discardableResult
    public mutating func finish() throws(XMLError) -> Data {
        guard !closed, started, stack.isEmpty else { throw .invalidStreamState }
        closed = true
        try check(xmlTextWriterEndDocument(writer))
        try check(xmlTextWriterFlush(writer))
        if sink != nil {
            try drainIfNeeded(force: true)
            return Data()
        }
        guard let bytes = xmlBufferContent(buffer) else { throw .serializationFailed }
        let span = unsafe Span<UInt8>(_unsafeStart: bytes, count: Int(xmlBufferLength(buffer)))
        return XMLDocument.data(span)
    }

    private mutating func check(_ status: Int32) throws(XMLError) {
        guard status >= 0 else {
            closed = true
            throw .serializationFailed
        }
    }

    private mutating func drainIfNeeded(force: Bool = false) throws(XMLError) {
        guard let sink else { return }
        let count = Int(xmlBufferLength(buffer))
        guard count > 0, force || count >= 8192, let bytes = xmlBufferContent(buffer) else { return }
        let span = unsafe Span<UInt8>(_unsafeStart: bytes, count: count)
        do {
            try sink(span)
        } catch {
            closed = true
            throw (error as? XMLError) ?? .streamIO(String(describing: error))
        }
        xmlBufferEmpty(buffer)
    }
}
