import CLibXML2

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension XMLSchema {
    /// Load a standalone schema or inline simple, compatible XSD and RNG includes.
    ///
    /// - Parameters:
    ///   - uri: The URI to resolve.
    ///   - kind: The validation language of the input.
    ///   - resolver: The loader and access policy used for resource requests.
    public init(resource uri: XMLURI, kind: Kind, resolver: XMLResourceResolver) throws(XMLError) {
        let resource = try resolver.resource(uri)
        switch kind {
        case .dtd, .schematron:
            try self.init(data: resource.data, kind: kind)
        case .xsd, .relaxNG:
            try self.init(kind: kind) { log throws(XMLError) in
                let document = try XMLDocument(data: resource.data, options: [.rejectDoctype]) {
                    log.entries.append($0)
                }
                try document.inlineSchemas(resource.uri, kind: kind, graph: XMLResourceGraph(resolver))
                return document
            }
        }
    }
}

extension XMLDocument {
    fileprivate func inlineSchemas(
        _ uri: XMLURI,
        kind: XMLSchema.Kind,
        graph: XMLResourceGraph
    ) throws(XMLError) {
        let xsd = kind == .xsd
        let namespace = xsd ? "http://www.w3.org/2001/XMLSchema" : "http://relaxng.org/ns/structure/1.0"
        guard let root, root.namespaceURI == namespace else { throw .externalResourceDenied }
        swiftXMLSetDocumentBase(tree.pointer, uri.string)
        for include in root.children where include.namespaceURI == namespace && include.name == "include" {
            guard include.childElements.isEmpty else { throw .externalResourceDenied }
            let target = try include.reference(xsd ? "schemaLocation" : "href")
            try graph.visit(target) { base, data throws(XMLError) in
                let child = try XMLDocument(data: data, options: [.rejectDoctype])
                guard let declarations = child.root, declarations.name == (xsd ? "schema" : "grammar"),
                    root.name == declarations.name,
                    root.attributes.count == declarations.attributes.count,
                    root.attributes.allSatisfy({ declarations.attributes.contains($0) })
                else { throw .externalResourceDenied }
                try child.inlineSchemas(base, kind: kind, graph: graph)
                for declaration in declarations.childElements {
                    let copy = try declaration.node.copy(to: root)
                    xmlUnlinkNode(copy.pointer)
                    guard xmlAddPrevSibling(include.pointer, copy.pointer) != nil else {
                        tree.retainDetached(copy.pointer)
                        throw .allocationFailed
                    }
                }
                try include.node.remove()
            }
        }
    }
}
