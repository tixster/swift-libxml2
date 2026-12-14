import CLibXML2
#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

private final class DiagnosticCollector {
    var entries: [XMLDiagnostic] = []
    var rejectedDoctype: (line: Int, column: Int)?
}

extension XMLDocument {
    /// A character encoding accepted by libxml2.
    public enum Encoding: String, Sendable {
        /// UTF-8 character encoding.
        case utf8 = "UTF-8"
        /// UTF-16 character encoding.
        case utf16 = "UTF-16"
        /// ISO-8859-1 character encoding.
        case isoLatin1 = "ISO-8859-1"
        /// US-ASCII character encoding.
        case ascii = "US-ASCII"
    }

    /// Format-specific options are ignored for the other format.
    public struct ParseOptions: OptionSet, Sendable {
        /// The combined option bits.
        public let rawValue: UInt8
        /// Combines parser options from a bit mask.
        ///
        /// - Parameters:
        ///   - rawValue: The combined option bits.
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        /// Discard blank text nodes identified as ignorable by the parser.
        public static let removeBlankText = Self(rawValue: 1 << 0)
        /// Attempt to construct a tree from malformed XML.
        public static let recover = Self(rawValue: 1 << 1)
        /// Represent CDATA sections as ordinary text.
        public static let mergeCDATA = Self(rawValue: 1 << 2)
        /// Suppress implied HTML wrappers such as html and body.
        public static let noImpliedElements = Self(rawValue: 1 << 3)
        /// Suppress the default HTML document type declaration.
        public static let noDefaultDoctype = Self(rawValue: 1 << 4)
        /// Stop XML parsing at a DOCTYPE declaration, even during recovery.
        public static let rejectDoctype = Self(rawValue: 1 << 5)

        fileprivate func flags(for format: Format) -> Int32 {
            switch format {
            case .xml:
                var flags = XML_PARSE_NONET.rawValue
                if contains(.recover) { flags |= XML_PARSE_RECOVER.rawValue }
                if contains(.removeBlankText) { flags |= XML_PARSE_NOBLANKS.rawValue }
                if contains(.mergeCDATA) { flags |= XML_PARSE_NOCDATA.rawValue }
                return Int32(flags)
            case .html:
                var flags = HTML_PARSE_NONET.rawValue
                if contains(.removeBlankText) { flags |= HTML_PARSE_NOBLANKS.rawValue }
                if contains(.noImpliedElements) { flags |= HTML_PARSE_NOIMPLIED.rawValue }
                if contains(.noDefaultDoctype) { flags |= HTML_PARSE_NODEFDTD.rawValue }
                return Int32(flags)
            }
        }
    }

    /// String input is UTF-8. Diagnostics are delivered synchronously before returning or throwing.
    ///
    /// - Parameters:
    ///   - source: The input XML string.
    ///   - format: The XML or HTML parsing mode.
    ///   - options: Parser flags for this input.
    ///   - baseURI: The source location for resolving relative references without loading resources.
    ///   - onDiagnostic: Receives each diagnostic synchronously before parsing returns.
    public init(
        _ source: String,
        format: Format = .xml,
        options: ParseOptions = [],
        baseURI: XMLURI? = nil,
        onDiagnostic: (XMLDiagnostic) -> Void = { _ in }
    ) throws(XMLError) {
        var source = source
        let result = source.withUTF8 { bytes in
            Self.parse(bytes.span, format: format, encoding: .utf8, options: options, onDiagnostic: onDiagnostic)
        }
        self.tree = try result.get()
        self.format = format
        if let baseURI { tree.setSourceURI(baseURI) }
    }

    /// Omit the encoding for libxml2 detection.
    ///
    /// - Parameters:
    ///   - data: The input bytes in document order.
    ///   - format: The XML or HTML parsing mode.
    ///   - encoding: The input character encoding, or nil for automatic detection.
    ///   - options: Parser flags for this input.
    ///   - baseURI: The source location for resolving relative references without loading resources.
    ///   - onDiagnostic: Receives each diagnostic synchronously before parsing returns.
    public init(
        data: Data,
        format: Format = .xml,
        encoding: Encoding? = nil,
        options: ParseOptions = [],
        baseURI: XMLURI? = nil,
        onDiagnostic: (XMLDiagnostic) -> Void = { _ in }
    ) throws(XMLError) {
        try self.init(
            bytes: data.span,
            format: format,
            encoding: encoding,
            options: options,
            baseURI: baseURI,
            onDiagnostic: onDiagnostic
        )
    }

    /// Parses borrowed bytes synchronously and retains the resulting tree.
    ///
    /// - Parameters:
    ///   - bytes: The input bytes borrowed for the duration of this call.
    ///   - format: The XML or HTML parsing mode.
    ///   - encoding: The input character encoding, or nil for automatic detection.
    ///   - options: Parser flags for this input.
    ///   - baseURI: The source location for resolving relative references without loading resources.
    ///   - onDiagnostic: Receives each diagnostic synchronously before parsing returns.
    public init(
        bytes: Span<UInt8>,
        format: Format = .xml,
        encoding: Encoding? = nil,
        options: ParseOptions = [],
        baseURI: XMLURI? = nil,
        onDiagnostic: (XMLDiagnostic) -> Void = { _ in }
    ) throws(XMLError) {
        self.tree = try Self.parse(
            bytes,
            format: format,
            encoding: encoding,
            options: options,
            onDiagnostic: onDiagnostic
        ).get()
        self.format = format
        if let baseURI { tree.setSourceURI(baseURI) }
    }

    private static func parse(
        _ bytes: Span<UInt8>,
        format: Format,
        encoding: Encoding?,
        options: ParseOptions,
        onDiagnostic: (XMLDiagnostic) -> Void
    ) -> Result<Tree, XMLError> {
        func reject(_ message: String, line: Int, column: Int) -> Result<Tree, XMLError> {
            onDiagnostic(XMLDiagnostic(message: message, line: line, column: column))
            return .failure(.parse(message: message, line: line, column: column))
        }

        guard bytes.count <= Int32.max else { return .failure(.inputTooLarge) }
        guard !bytes.isEmpty else {
            return reject("Empty document", line: 1, column: 1)
        }
        if encoding == .utf8 {
            for index in bytes.indices where bytes[index] == 0 {
                var line = 1
                var lineStart = 0
                for offset in 0..<index where bytes[offset] == 10 {
                    line += 1
                    lineStart = offset + 1
                }
                return reject("Unexpected NUL byte", line: line, column: index - lineStart + 1)
            }
        }
        _ = LibXMLRuntime.initialized
        let context = format == .xml ? xmlNewParserCtxt() : htmlNewParserCtxt()
        guard let context else { return .failure(.allocationFailed) }
        let collector = DiagnosticCollector()
        defer {
            withExtendedLifetime(collector) {
                if format == .xml { xmlFreeParserCtxt(context) } else { htmlFreeParserCtxt(context) }
            }
        }

        let rejectDoctype: internalSubsetSAXFunc = { context, _, _, _ in
            guard let context else { return }
            let position = (Int(xmlSAX2GetLineNumber(context)), Int(xmlSAX2GetColumnNumber(context)))
            guard let data = swiftXMLStopAtDoctype(context) else { return }
            Unmanaged<DiagnosticCollector>.fromOpaque(data).takeUnretainedValue().rejectedDoctype = position
        }
        let document = swiftXMLRead(
            context,
            bytes,
            format == .html,
            encoding?.rawValue,
            options.flags(for: format),
            Unmanaged.passUnretained(collector).toOpaque(),
            options.contains(.rejectDoctype) ? rejectDoctype : nil
        ) { userData, error in
            guard let data = swiftXMLDiagnosticSink(userData), let error else { return }
            let collector = Unmanaged<DiagnosticCollector>.fromOpaque(data).takeUnretainedValue()
            collector.entries.append(XMLDiagnostic(error.pointee))
        }
        if let position = collector.rejectedDoctype {
            if let document { xmlFreeDoc(document) }
            return reject("DOCTYPE is disabled", line: position.line, column: position.column)
        }
        if let error = xmlCtxtGetLastError(context) {
            let last = XMLDiagnostic(error.pointee)
            if collector.entries.last != last { collector.entries.append(last) }
        }
        collector.entries.forEach(onDiagnostic)
        guard let document else {
            guard let last = collector.entries.last else { return reject("Invalid document", line: 0, column: 0) }
            return .failure(.parse(message: last.message, line: last.line, column: last.column))
        }
        return .success(Tree(document))
    }
}
