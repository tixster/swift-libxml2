import CLibXML2

extension XMLDocument.Tree {
    var isHTML: Bool { pointer.pointee.type == XML_HTML_DOCUMENT_NODE }

    func setSourceURI(_ uri: XMLURI) {
        sourceURI = uri
        if !isHTML { xmlNodeSetBase(swiftXMLDocumentNode(pointer), uri.string) }
    }

    var htmlBaseURI: XMLURI? {
        let nodes = XMLNodeSequence(tree: self, parent: nil, recursive: true)
        let elements = XMLElementSequence(nodes: nodes)
        guard let base = elements.named("base").first(where: { $0.hasAttribute("href") }),
            let href = base[attribute: "href"]
        else { return sourceURI }
        if let sourceURI { return (try? sourceURI.resolving(href)) ?? sourceURI }
        return try? XMLURI(href)
    }
}

extension XMLElement {
    /// Resolves an attribute against the current document base without retrieving the resource.
    /// Returns nil for missing attributes or relative references without an absolute base.
    ///
    /// - Parameter attribute: The unqualified attribute containing a URI reference.
    public func resolvedURI(for attribute: String) throws(XMLError) -> XMLURI? {
        guard let value = self[attribute: attribute] else { return nil }
        let reference = try XMLURI(value)
        if reference.scheme != nil { return reference }
        let base = tree.isHTML && name == "base" ? tree.sourceURI : baseURI
        guard let base, base.scheme != nil else { return nil }
        return try base.resolving(value)
    }
}

extension XMLDocument {
    /// Parses an HTML string with libxml2's HTML parser.
    ///
    /// - Parameters:
    ///   - html: HTML source encoded as a Swift string.
    ///   - options: HTML parser flags.
    ///   - baseURI: The page location before any base element is applied.
    ///   - onDiagnostic: Receives parser diagnostics synchronously.
    public init(
        html: String,
        options: ParseOptions = [],
        baseURI: XMLURI? = nil,
        onDiagnostic: (XMLDiagnostic) -> Void = { _ in }
    ) throws(XMLError) {
        try self.init(html, format: .html, options: options, baseURI: baseURI, onDiagnostic: onDiagnostic)
    }

    /// The head element of an HTML document, when present.
    public var head: XMLElement? { format == .html ? root?[child: "head"] : nil }

    /// The body element of an HTML document, when present.
    public var body: XMLElement? { format == .html ? root?[child: "body"] : nil }

    /// The normalized text of the first title in the HTML head.
    public var title: String? { head?[child: "title"]?.normalizedText }

    /// HTML anchors with an href, in document order.
    public var links: [XMLElement] {
        guard format == .html else { return [] }
        return descendantElements.filter { $0.name == "a" && $0.hasAttribute("href") }
    }

    /// All HTML image elements in document order.
    public var images: [XMLElement] { format == .html ? descendants(named: "img") : [] }

    /// First matching HTML metadata value by case-insensitive name.
    ///
    /// - Parameter name: The metadata name, such as description.
    public func meta(_ name: String) -> String? {
        head?.childElements.first {
            $0.name == "meta" && $0[attribute: "name"]?.lowercased() == name.lowercased()
        }?[attribute: "content"]
    }

    /// First matching HTML metadata value by exact property name.
    ///
    /// - Parameter property: A property such as og:image.
    public func meta(property: String) -> String? {
        head?.childElements.first {
            $0.name == "meta" && $0[attribute: "property"] == property
        }?[attribute: "content"]
    }

    /// The resolved canonical HTML link, or nil if absent, malformed or unresolved.
    public var canonicalURL: XMLURI? {
        let link = head?.childElements.first {
            $0.name == "link" && $0.hasAttribute("href")
                && $0[attribute: "rel"]?.htmlTokens.contains { $0.lowercased() == "canonical" } == true
        }
        return try? link?.resolvedURI(for: "href")
    }
}
