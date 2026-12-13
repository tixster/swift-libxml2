import CLibXML2

/// A snapshot of a parser diagnostic. The numeric domain and code come from libxml2.
public struct XMLDiagnostic: Equatable, Sendable {
    /// The diagnostic level assigned by the parser or validator.
    public enum Severity: Sendable {
        /// A nonfatal condition that may affect the result.
        case warning
        /// A processing error that may allow recovery.
        case error
        /// A failure that prevents normal processing.
        case fatal
    }

    /// The level of this diagnostic.
    public let severity: Severity
    /// The numeric libxml2 subsystem that issued the diagnostic.
    public let domain: Int
    /// The libxml2 error number, or zero for a wrapper diagnostic.
    public let code: Int
    /// The diagnostic text copied from the parser or validator.
    public let message: String
    /// The reported line number, or zero if unknown.
    public let line: Int
    /// The reported column, or zero if unknown.
    public let column: Int

    // Preflight failures have no libxml2 domain or code.
    init(message: String, line: Int, column: Int) {
        self.message = message
        self.line = line
        self.column = column
        severity = .fatal
        domain = 0
        code = 0
    }

    init(_ error: xmlError) {
        severity =
            switch error.level {
            case XML_ERR_WARNING: .warning
            case XML_ERR_FATAL: .fatal
            default: .error
            }
        domain = Int(error.domain)
        code = Int(error.code)
        var text = error.message.map { String(cString: $0) } ?? "Invalid document"
        while text.last?.isNewline == true { text.removeLast() }
        message = text
        line = Int(error.line)
        column = Int(error.int2)
    }
}

extension XMLDiagnostic {
    var parseError: XMLError { .parse(message: message, line: line, column: column) }
}
