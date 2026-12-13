import CLibXML2

/// A schema mismatch is a validation result. Validator failures throw XMLError.
public struct XMLValidationReport: Sendable, Equatable {
    /// Whether the document satisfies the schema.
    public let isValid: Bool
    /// Messages collected during this validation.
    public let diagnostics: [XMLDiagnostic]
}

/// Each compilation and validation owns its own synchronous callback sink.
final class ValidationDiagnostics {
    var entries: [XMLDiagnostic] = []
    var userData: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    static let record: xmlStructuredErrorFunc = { data, error in
        guard let data, let error else { return }
        let sink = Unmanaged<ValidationDiagnostics>.fromOpaque(data).takeUnretainedValue()
        sink.entries.append(XMLDiagnostic(error.pointee))
    }

    func messages(or fallback: String) -> [XMLDiagnostic] {
        entries.isEmpty ? [XMLDiagnostic(message: fallback, line: 0, column: 0)] : entries
    }

    func report(_ status: Int32) throws(XMLError) -> XMLValidationReport {
        guard status >= 0 else { throw .validationFailed(messages(or: "Validator failed")) }
        let valid = status == 0 && !entries.contains { $0.severity != .warning }
        return XMLValidationReport(
            isValid: valid,
            diagnostics: valid ? entries : messages(or: "Document violates schema")
        )
    }
}
