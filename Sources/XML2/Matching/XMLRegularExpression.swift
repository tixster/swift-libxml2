import CLibXML2

/// XML Schema regular expression syntax. Matching covers the whole value.
public struct XMLRegularExpression: ~Copyable {
    private let pointer: SwiftXMLRegexp
    /// The original expression supplied for compilation.
    public let source: String

    /// Compiles a whole-value XML Schema regular expression.
    ///
    /// - Parameters:
    ///   - source: An XML Schema regular expression.
    public init(_ source: String) throws(XMLError) {
        try XMLFeature.regularExpression.require()
        guard !source.utf8.contains(0), let regex = swiftXMLCompileRegex(source) else {
            throw .invalidRegularExpression(source)
        }
        self.pointer = regex
        self.source = source
    }

    deinit { swiftXMLFreeRegex(pointer) }

    /// Returns whether the entire string matches the expression.
    ///
    /// - Parameters:
    ///   - value: The entire string to test.
    public func matches(_ value: String) throws(XMLError) -> Bool {
        guard !value.utf8.contains(0) else { throw .invalidContent }
        let status = swiftXMLRegexExec(pointer, value)
        guard status >= 0 else { throw .invalidRegularExpression(source) }
        return status == 1
    }
}
