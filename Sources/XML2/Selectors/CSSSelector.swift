extension XMLQueryable where Self: ~Copyable {
    /// Selects descendants in document order using the supported CSS subset.
    /// Supports type, universal, ID, class, attribute, child, descendant and grouped selectors.
    ///
    /// - Parameter selector: A CSS selector relative to this document or element.
    public func select(_ selector: String) throws(XMLError) -> [XMLElement] {
        var parser = CSSSelector(selector, html: descendantElements.nodes.tree.isHTML)
        return try xpath(parser.expression(), namespaces: [:]).elements()
    }

    /// Returns the first matching descendant in document order, or nil.
    ///
    /// - Parameter selector: A CSS selector relative to this document or element.
    public func selectFirst(_ selector: String) throws(XMLError) -> XMLElement? {
        var parser = CSSSelector(selector, html: descendantElements.nodes.tree.isHTML)
        return try firstElement(matching: "(" + parser.expression() + ")[1]")
    }
}

/// Only fixed XPath operators and quoted literals are emitted, never raw selector fragments.
private struct CSSSelector {
    private let source: String
    private let html: Bool
    private var input: ArraySlice<UInt8>
    private var invalid: XMLError { .invalidSelector(source) }

    init(_ source: String, html: Bool) {
        self.source = source
        self.html = html
        input = ArraySlice(source.utf8)
    }

    mutating func expression() throws(XMLError) -> String {
        guard !input.contains(0) else { throw invalid }
        _ = spaces()
        var result = ".//"
        while true {
            result += try compound()
            let spaced = spaces()
            if input.isEmpty { return result }
            if consume(",") {
                result += " | .//"
            } else if consume(">") {
                result += "/"
            } else if spaced {
                result += "//"
            } else {
                throw invalid
            }
            _ = spaces()
        }
    }

    private mutating func compound() throws(XMLError) -> String {
        let start = input.count
        var result = "*"
        if !consume("*"), let first = input.first, isIdentifierStart(first) {
            let name = try identifier()
            result += "[local-name()=" + literal(html ? name.lowercased() : name) + "]"
        }
        while true {
            if consume("#") {
                result += "[@id=" + literal(try identifier()) + "]"
            } else if consume(".") {
                let token = try identifier()
                result += "[contains(concat(' ',normalize-space(@class),' ')," + literal(" " + token + " ") + ")]"
            } else if consume("[") {
                result += try attribute()
            } else {
                guard input.count < start else { throw invalid }
                return result
            }
        }
    }

    private mutating func attribute() throws(XMLError) -> String {
        _ = spaces()
        let name = try identifier()
        let field = "@*[namespace-uri()='' and local-name()=" + literal(html ? name.lowercased() : name) + "]"
        _ = spaces()
        if consume("]") { return "[" + field + "]" }
        let op = ["=", "^=", "$=", "*=", "~=", "|="].first { input.starts(with: $0.utf8) }
        guard let op else { throw invalid }
        input.removeFirst(op.utf8.count)
        _ = spaces()
        let value: String
        if let quote = input.first, quote == 34 || quote == 39 {
            input.removeFirst()
            let bytes = input.prefix { $0 != quote && $0 != 92 && $0 != 10 && $0 != 13 && $0 != 12 }
            input.removeFirst(bytes.count)
            guard input.popFirst() == quote else { throw invalid }
            value = String(decoding: bytes, as: UTF8.self)
        } else {
            value = try identifier()
        }
        _ = spaces()
        guard consume("]") else { throw invalid }
        let argument = literal(value)
        let test: String
        switch op {
        case "=": test = ".=" + argument
        case "|=": test = ".=" + argument + " or starts-with(.," + literal(value + "-") + ")"
        case _ where value.isEmpty: return "[false()]"
        case "^=": test = "starts-with(.," + argument + ")"
        case "$=": test = "substring(.,string-length(.) - string-length(" + argument + ") + 1)=" + argument
        case "*=": test = "contains(.," + argument + ")"
        default:
            if value.utf8.contains(where: isHTMLSpace) { return "[false()]" }
            test = "contains(concat(' ',normalize-space(.),' ')," + literal(" " + value + " ") + ")"
        }
        return "[" + field + "[" + test + "]]"
    }

    private func literal(_ value: String) -> String {
        // The grammar excludes escapes, so a value can contain at most one quote style.
        value.utf8.contains(39) ? "\"" + value + "\"" : "'" + value + "'"
    }

    private func isIdentifierStart(_ byte: UInt8) -> Bool {
        byte == 45 || byte == 95 || (65...90).contains(byte) || (97...122).contains(byte) || byte >= 128
    }

    private mutating func identifier() throws(XMLError) -> String {
        guard let first = input.first, isIdentifierStart(first) else { throw invalid }
        let bytes = input.prefix { isIdentifierStart($0) || (48...57).contains($0) }
        if first == 45, bytes.count == 1 || !isIdentifierStart(bytes[bytes.startIndex + 1]) { throw invalid }
        input.removeFirst(bytes.count)
        return String(decoding: bytes, as: UTF8.self)
    }

    private mutating func consume(_ token: String) -> Bool {
        guard input.starts(with: token.utf8) else { return false }
        input.removeFirst(token.utf8.count)
        return true
    }

    private mutating func spaces() -> Bool {
        let count = input.prefix(while: isHTMLSpace).count
        input.removeFirst(count)
        return count > 0
    }
}
