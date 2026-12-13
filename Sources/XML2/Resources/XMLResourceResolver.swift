import CLibXML2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Synchronous resource access scoped to an operation. No fallback to native I/O.
public struct XMLResourceResolver {
    /// Loads the requested URI synchronously and returns owned bytes.
    public typealias Loader = (XMLURI) throws -> Data
    private let load: Loader
    private var redirect: (XMLURI) throws -> XMLURI

    /// Delegates all resource requests to the supplied synchronous loader.
    ///
    /// - Parameters:
    ///   - load: A synchronous closure that returns the resource bytes or throws.
    public init(_ load: @escaping Loader) {
        self.load = load
        redirect = { $0 }
    }

    /// The allowlist applies to the actual URI passed to the loader.
    ///
    /// - Parameters:
    ///   - uris: The exact destinations allowed after catalog mapping.
    ///   - load: A synchronous closure that returns the resource bytes or throws.
    public init(allowing uris: [XMLURI], load: @escaping Loader) {
        let allowed = Set(uris.map { Array($0.string.utf8) })
        self.init { uri in
            guard allowed.contains(Array(uri.string.utf8)) else { throw XMLError.externalResourceDenied }
            return try load(uri)
        }
    }

    /// Only regular files under this directory. Symlink components are rejected.
    ///
    /// - Parameters:
    ///   - directory: The trusted directory containing permitted regular files.
    public static func files(in directory: URL) throws(XMLError) -> Self {
        let root = try ResourceDirectory(directory)
        return Self { try root.read($0) }
    }

    private final class Catalog {
        let value: XMLCatalog
        init(_ value: consuming XMLCatalog) { self.value = value }
    }

    /// Map URI and system identifiers before checking the destination policy.
    ///
    /// - Parameters:
    ///   - catalog: The private catalog whose ownership is transferred to the resolver.
    public func using(_ catalog: consuming XMLCatalog) -> Self {
        let owner = Catalog(catalog)
        var result = self
        result.redirect = { uri in
            guard let mapped = owner.value.resolve(uri: uri.string) ?? owner.value.resolve(systemID: uri.string)
            else { return uri }
            #if os(Windows)
                if mapped.utf8.dropFirst().starts(with: [58, 47]) || mapped.utf8.dropFirst().starts(with: [58, 92]) {
                    return try XMLURI(URL(fileURLWithPath: mapped).absoluteString)
                }
            #endif
            if mapped.hasPrefix("/") { return try XMLURI(URL(fileURLWithPath: mapped).absoluteString) }
            return try XMLURI(mapped)
        }
        return result
    }

    /// Loads the mapped resource under this resolver's policy.
    ///
    /// - Parameters:
    ///   - uri: The URI to resolve.
    public func data(for uri: XMLURI) throws(XMLError) -> Data {
        try resource(uri).data
    }

    func resource(_ uri: XMLURI) throws(XMLError) -> (uri: XMLURI, data: Data) {
        do {
            let target = try redirect(uri)
            return (target, try load(target))
        } catch let error as XMLError {
            throw error
        } catch {
            throw .streamIO(String(describing: error))
        }
    }
}

extension XMLDocument {
    /// Loads XML through a scoped resolver and rejects any DOCTYPE.
    ///
    /// - Parameters:
    ///   - uri: The URI to resolve.
    ///   - resolver: The loader and access policy used for resource requests.
    ///   - options: Parser flags for this input.
    public init(resource uri: XMLURI, resolver: XMLResourceResolver, options: ParseOptions = []) throws(XMLError) {
        let resource = try resolver.resource(uri)
        try self.init(data: resource.data, options: options.union(.rejectDoctype))
        swiftXMLSetDocumentBase(tree.pointer, resource.uri.string)
    }
}

/// Shared limits for a single expansion, including repeated references.
final class XMLResourceGraph {
    let resolver: XMLResourceResolver
    private var active = Set<String>()
    private var remaining = 256

    init(_ resolver: XMLResourceResolver) { self.resolver = resolver }

    func visit(
        _ uri: XMLURI,
        _ body: (XMLURI, Data) throws(XMLError) -> Void
    ) throws(XMLError) {
        guard remaining > 0, active.count < 32, !active.contains(uri.string) else {
            throw .externalResourceDenied
        }
        remaining -= 1
        let resource = try resolver.resource(uri)
        guard active.insert(resource.uri.string).inserted else { throw .externalResourceDenied }
        defer { active.remove(resource.uri.string) }
        try body(resource.uri, resource.data)
    }
}

extension XMLElement {
    func reference(_ attribute: String) throws(XMLError) -> XMLURI {
        guard let href = self[attribute: attribute], !href.isEmpty, let baseURI else {
            throw .externalResourceDenied
        }
        return try baseURI.resolving(href)
    }
}
