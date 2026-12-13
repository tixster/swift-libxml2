import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension XMLDocument {
    /// Expand XInclude in an independent document. The file URL is the base for
    /// relative references, not a sandbox. Only process trusted inclusion graphs.
    ///
    /// - Parameters:
    ///   - url: A trusted local file URL. Dependencies must also be trusted.
    public func resolvingXIncludes(trustedBaseURL url: URL) throws(XMLError) -> XMLDocument {
        try XMLFeature.xInclude.require()
        try url.requireLocalXMLFile()
        guard format == .xml else { throw .invalidTreeOperation }
        guard let copy = xmlCopyDoc(tree.pointer, 1) else { throw .allocationFailed }
        let owner = Tree(copy)
        guard swiftXMLInclude(copy, url.absoluteString) >= 0 else { throw .includeFailed }
        return XMLDocument(includedTree: owner)
    }

    private init(includedTree: Tree) {
        tree = includedTree
        format = .xml
    }
}

extension XMLDocument {
    /// Use the actual document URI after catalog remapping.
    ///
    /// - Parameters:
    ///   - resolver: The loader and access policy used for resource requests.
    public func resolvingXIncludes(resolver: XMLResourceResolver) throws(XMLError) -> XMLDocument {
        guard let url = tree.pointer.pointee.URL else { throw .externalResourceDenied }
        return try resolvingXIncludes(baseURI: XMLURI(String(cString: url)), resolver: resolver)
    }

    /// Resolve whole XML elements or UTF-8 text without calling native loaders.
    ///
    /// - Parameters:
    ///   - baseURI: The base for resolving relative inclusion references.
    ///   - resolver: The loader and access policy used for resource requests.
    public func resolvingXIncludes(baseURI: XMLURI, resolver: XMLResourceResolver) throws(XMLError) -> XMLDocument {
        guard format == .xml else { throw .invalidTreeOperation }
        guard xmlGetIntSubset(tree.pointer) == nil else { throw .externalResourceDenied }
        guard let copy = xmlCopyDoc(tree.pointer, 1) else { throw .allocationFailed }
        let result = XMLDocument(includedTree: Tree(copy))
        try result.expandIncludes(baseURI, graph: XMLResourceGraph(resolver))
        return result
    }

    private func expandIncludes(_ base: XMLURI, graph: XMLResourceGraph) throws(XMLError) {
        swiftXMLSetDocumentBase(tree.pointer, base.string)
        let includes = try elements(matching: "//xi:include", namespaces: ["xi": "http://www.w3.org/2001/XInclude"])
        for include in includes {
            guard include.childElements.isEmpty, include[attribute: "xpointer"] == nil else { throw .includeFailed }
            let target = try include.reference("href")
            guard target.fragment == nil else { throw .includeFailed }
            try graph.visit(target) { uri, bytes throws(XMLError) in
                switch include[attribute: "parse"] ?? "xml" {
                case "xml":
                    let child = try XMLDocument(data: bytes, options: [.rejectDoctype])
                    try child.expandIncludes(uri, graph: graph)
                    guard let root = child.root else { throw .includeFailed }
                    if let base = root.baseURI { xmlNodeSetBase(root.pointer, base.string) }
                    try include.node.replace(withCopyOf: root.node)
                case "text":
                    guard include.parent != nil, (include[attribute: "encoding"] ?? "utf-8").lowercased() == "utf-8",
                        let text = String(data: bytes, encoding: .utf8)
                    else { throw .includeFailed }
                    let child = try XMLDocument(root: "text")
                    guard let node = try child.root?.appendText(text) else { throw .includeFailed }
                    try include.node.replace(withCopyOf: node)
                default: throw .includeFailed
                }
            }
        }
    }
}
