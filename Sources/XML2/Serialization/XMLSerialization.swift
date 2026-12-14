import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension XMLDocument {
    /// Flags controlling the output representation.
    public struct SerializationOptions: OptionSet, Sendable {
        /// The combined option bits.
        public let rawValue: UInt8
        /// Combines output flags from a bit mask.
        ///
        /// - Parameters:
        ///   - rawValue: The combined option bits.
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        /// Request indentation from the serializer.
        public static let prettyPrinted = Self(rawValue: 1 << 0)
        /// Omit the XML declaration from the serialized output.
        public static let omitDeclaration = Self(rawValue: 1 << 1)
        /// Write separate opening and closing tags for empty elements.
        public static let expandEmptyElements = Self(rawValue: 1 << 2)

        fileprivate var flags: Int32 {
            var flags: Int32 = 0
            if contains(.prettyPrinted) { flags |= Int32(XML_SAVE_FORMAT.rawValue) }
            if contains(.omitDeclaration) { flags |= Int32(XML_SAVE_NO_DECL.rawValue) }
            if contains(.expandEmptyElements) { flags |= Int32(XML_SAVE_NO_EMPTY.rawValue) }
            return flags
        }
    }

    /// XML defaults to UTF-8. HTML uses the native HTML serializer by default.
    ///
    /// - Parameters:
    ///   - encoding: The character encoding for the output bytes.
    ///   - options: Formatting and declaration flags for the output.
    public func serialized(
        encoding: Encoding? = nil,
        options: SerializationOptions = []
    ) throws(XMLError) -> Data {
        try tree.withSerializedBytes(encoding: encoding, options: options, body: Self.data)
    }

    /// Borrow the serialized bytes for a synchronous operation without copying them into Data.
    ///
    /// - Parameters:
    ///   - encoding: The character encoding for the output bytes.
    ///   - options: Formatting and declaration flags for the output.
    ///   - body: A synchronous operation on bytes valid only during the call.
    public func withSerializedBytes<Result: ~Copyable>(
        encoding: Encoding? = nil,
        options: SerializationOptions = [],
        _ body: (Span<UInt8>) throws(XMLError) -> Result
    ) throws(XMLError) -> Result {
        try tree.withSerializedBytes(encoding: encoding, options: options, body: body)
    }

    /// A short buffer is left unchanged.
    ///
    /// - Parameters:
    ///   - output: Writable storage that must fit the complete serialized representation.
    ///   - encoding: The character encoding for the output bytes.
    ///   - options: Formatting and declaration flags for the output.
    @discardableResult
    public func serialize(
        into output: inout MutableSpan<UInt8>,
        encoding: Encoding? = nil,
        options: SerializationOptions = []
    ) throws(XMLError) -> Int {
        try tree.withSerializedBytes(encoding: encoding, options: options) { bytes throws(XMLError) in
            guard output.count >= bytes.count else { throw .insufficientCapacity(required: bytes.count) }
            Self.write(bytes, into: &output)
            return bytes.count
        }
    }

    static func data(_ bytes: Span<UInt8>) -> Data {
        var data = Data(count: bytes.count)
        var output = data.mutableSpan
        write(bytes, into: &output)
        return data
    }

    private static func write(_ bytes: Span<UInt8>, into output: inout MutableSpan<UInt8>) {
        for index in bytes.indices { output[index] = bytes[index] }
    }
}

extension XMLNode {
    /// Borrow a serialized fragment while retaining the owning tree.
    ///
    /// - Parameters:
    ///   - encoding: The character encoding for the output bytes.
    ///   - options: Formatting and declaration flags for the output.
    ///   - body: A synchronous operation on bytes valid only during the call.
    public func withSerializedBytes<Result: ~Copyable>(
        encoding: XMLDocument.Encoding = .utf8,
        options: XMLDocument.SerializationOptions = [],
        _ body: (Span<UInt8>) throws(XMLError) -> Result
    ) throws(XMLError) -> Result {
        try tree.withSerializedBytes(node: pointer, encoding: encoding, options: options, body: body)
    }

    /// Serialize in the current namespace context. Inherited declarations stay on ancestors.
    ///
    /// - Parameters:
    ///   - encoding: The character encoding for the output bytes.
    ///   - options: Formatting and declaration flags for the output.
    public func serialized(
        encoding: XMLDocument.Encoding = .utf8,
        options: XMLDocument.SerializationOptions = []
    ) throws(XMLError) -> Data {
        try tree.withSerializedBytes(node: pointer, encoding: encoding, options: options, body: XMLDocument.data)
    }
}

extension XMLDocument.Tree {
    fileprivate func withSerializedBytes<Result: ~Copyable>(
        node: xmlNodePtr? = nil,
        syntax: XMLDocument.Format? = nil,
        childrenOnly: Bool = false,
        encoding: XMLDocument.Encoding?,
        options: XMLDocument.SerializationOptions,
        body: (Span<UInt8>) throws(XMLError) -> Result
    ) throws(XMLError) -> Result {
        defer { withExtendedLifetime(self) {} }
        let html = syntax.map { $0 == .html } ?? (pointer.pointee.type == XML_HTML_DOCUMENT_NODE)
        if html && node == nil && encoding == nil && options.isEmpty {
            var size: Int32 = 0
            guard let bytes = swiftHTMLDump(pointer, &size) else { throw .serializationFailed }
            defer { swiftXMLFree(bytes) }
            guard size > 0 else { throw .serializationFailed }
            let span = unsafe Span<UInt8>(_unsafeStart: bytes, count: Int(size))
            return try body(span)
        }

        // Saving HTML with an explicit encoding can update its meta tags.
        let copy = html && node == nil ? xmlCopyDoc(pointer, 1) : nil
        if html && node == nil && copy == nil { throw .allocationFailed }
        defer { if let copy { xmlFreeDoc(copy) } }
        guard let buffer = xmlBufferCreate() else { throw .allocationFailed }
        defer { xmlBufferFree(buffer) }
        let flags = options.flags | Int32(html ? XML_SAVE_AS_HTML.rawValue : XML_SAVE_AS_XML.rawValue)
        guard let context = xmlSaveToBuffer(buffer, (encoding ?? .utf8).rawValue, flags) else {
            throw .serializationFailed
        }
        var failed = false
        if let node, childrenOnly {
            var current = node.pointee.children
            while let child = current {
                if xmlSaveTree(context, child) < 0 {
                    failed = true
                    break
                }
                current = child.pointee.next
            }
        } else if let node {
            failed = xmlSaveTree(context, node) < 0
        } else {
            failed = xmlSaveDoc(context, copy ?? pointer) < 0
        }
        let closed = xmlSaveClose(context)
        guard !failed, closed >= 0, let bytes = xmlBufferContent(buffer) else { throw .serializationFailed }
        let span = unsafe Span<UInt8>(_unsafeStart: bytes, count: Int(xmlBufferLength(buffer)))
        return try body(span)
    }
}

extension XMLDocument {
    /// Serializes the document as UTF-8 using its XML or HTML syntax.
    ///
    /// - Parameters:
    ///   - options: Formatting and declaration flags for the output.
    public func serializedString(options: SerializationOptions = []) throws(XMLError) -> String {
        try withSerializedBytes(encoding: .utf8, options: options, Self.decodeUTF8)
    }

    fileprivate static func decodeUTF8(_ bytes: Span<UInt8>) -> String {
        bytes.withUnsafeBufferPointer { String(decoding: $0, as: UTF8.self) }
    }
}

extension XMLNode {
    /// Serializes this fragment in its current namespace context.
    ///
    /// - Parameters:
    ///   - options: Formatting and declaration flags for the output.
    public func serializedString(options: XMLDocument.SerializationOptions = []) throws(XMLError) -> String {
        try withSerializedBytes(encoding: .utf8, options: options, XMLDocument.decodeUTF8)
    }
}

extension XMLElement {
    /// Includes the element's own tags and preserves the document's XML or HTML syntax.
    ///
    /// - Parameters:
    ///   - options: Formatting and declaration flags for the output.
    public func serializedString(options: XMLDocument.SerializationOptions = []) throws(XMLError) -> String {
        try node.serializedString(options: options)
    }
}

extension XMLDocument {
    /// Serializes an XML document as a UTF-8 string. HTML documents retain HTML syntax.
    ///
    /// - Parameters:
    ///   - options: Formatting and declaration flags for the output.
    public func xmlString(options: SerializationOptions = []) throws(XMLError) -> String {
        try serializedString(options: options)
    }
}

extension XMLElement {
    /// Serializes all child nodes in HTML syntax.
    public func innerHTML() throws(XMLError) -> String { try markup(.html, childrenOnly: true) }

    /// Serializes the element and its contents in HTML syntax.
    public func outerHTML() throws(XMLError) -> String { try markup(.html, childrenOnly: false) }

    /// Serializes all child nodes in XML syntax in the current namespace context.
    public func innerXML() throws(XMLError) -> String { try markup(.xml, childrenOnly: true) }

    /// Serializes the element and its contents in XML syntax in the current namespace context.
    public func outerXML() throws(XMLError) -> String { try markup(.xml, childrenOnly: false) }

    private func markup(_ syntax: XMLDocument.Format, childrenOnly: Bool) throws(XMLError) -> String {
        if childrenOnly && isEmpty { return "" }
        return try tree.withSerializedBytes(
            node: pointer,
            syntax: syntax,
            childrenOnly: childrenOnly,
            encoding: .utf8,
            options: [],
            body: XMLDocument.decodeUTF8
        )
    }
}
