import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension URL {
    // Use forward slashes for libxml2 and component-wise directory lookups.
    var xmlFilePath: String {
        #if os(Windows)
            var bytes = path.utf8.map { $0 == 92 ? UInt8(47) : $0 }
            if bytes.count >= 4, bytes[0] == 47, bytes[2] == 58, bytes[3] == 47 { bytes.removeFirst() }
            return String(decoding: bytes, as: UTF8.self)
        #else
            return path
        #endif
    }

    func requireLocalXMLFile() throws(XMLError) {
        guard isFileURL, host == nil || host == "" || host == "localhost",
            !path.isEmpty, !path.utf8.contains(0)
        else { throw .externalResourceDenied }
    }
}

/// A private catalog. Loading it does not install a global resolver.
public struct XMLCatalog: ~Copyable {
    /// An exact lookup identifier for a private catalog mapping.
    public enum Key: Hashable, Sendable {
        /// Match a URI reference.
        case uri(String)
        /// Match a public identifier.
        case publicID(String)
        /// Match a system identifier.
        case systemID(String)
    }

    private let pointer: SwiftXMLCatalog?
    private var mappings: [Key: XMLURI] = [:]

    /// A private in-memory catalog with exact mappings.
    public init() { pointer = nil }

    /// Set a local override. Assign nil to restore the file-backed lookup.
    ///
    /// - Parameters:
    ///   - key: The exact catalog key to override.
    public subscript(_ key: Key) -> XMLURI? {
        get { mappings[key] }
        set { mappings[key] = newValue }
    }

    /// Trust the entry file and any catalogs it delegates to.
    ///
    /// - Parameters:
    ///   - url: A trusted local file URL. Dependencies must also be trusted.
    public init(trustedFileAt url: URL) throws(XMLError) {
        try XMLFeature.catalog.require()
        try url.requireLocalXMLFile()
        // xmlLoadACatalog can defer reading the file until the first lookup.
        guard let data = try? Data(contentsOf: url),
            let root = try? XMLDocument(data: data, options: [.rejectDoctype]).root,
            root.name == "catalog", root.namespaceURI == "urn:oasis:names:tc:entity:xmlns:xml:catalog",
            let catalog = swiftXMLLoadCatalog(url.xmlFilePath)
        else { throw .catalogLoadFailed }
        pointer = catalog
    }

    deinit { if let pointer { swiftXMLFreeCatalog(pointer) } }

    /// Resolves an external identifier, checking local system and public overrides first.
    ///
    /// - Parameters:
    ///   - publicID: The public identifier, if known.
    ///   - systemID: The system identifier, if known.
    public func resolve(publicID: String? = nil, systemID: String? = nil) -> String? {
        guard publicID != nil || systemID != nil,
            publicID?.utf8.contains(0) != true, systemID?.utf8.contains(0) != true
        else { return nil }
        if let systemID, let target = mappings[.systemID(systemID)] { return target.string }
        if let publicID, let target = mappings[.publicID(publicID)] { return target.string }
        guard let pointer else { return nil }
        return OwnedXMLString(swiftXMLResolve(pointer, publicID, systemID, nil))?.string
    }

    /// Looks up a URI and returns its mapped destination, if any.
    ///
    /// - Parameters:
    ///   - uri: The URI to resolve.
    public func resolve(uri: String) -> String? {
        guard !uri.utf8.contains(0) else { return nil }
        if let target = mappings[.uri(uri)] { return target.string }
        guard let pointer else { return nil }
        return OwnedXMLString(swiftXMLResolve(pointer, nil, nil, uri))?.string
    }
}
