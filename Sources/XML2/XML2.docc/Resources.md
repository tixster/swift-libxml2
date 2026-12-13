# Resolve external resources

Use ``XMLResourceResolver`` to control how document and schema references are loaded.

## Scoped loading

```swift
import XML2
#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

let book = try XMLURI("https://example.invalid/book.xml")
let chapter = try book.resolving("chapter.xml")
let resolver = XMLResourceResolver(allowing: [book, chapter]) { uri in
    if uri == chapter { return Data("<chapter>Swift</chapter>".utf8) }
    return Data(#"<book xmlns:xi="http://www.w3.org/2001/XInclude"><xi:include href="chapter.xml"/></book>"#.utf8)
}
let doc = try XMLDocument(resource: book, resolver: resolver)
let expanded = try doc.resolvingXIncludes(resolver: resolver)
print(expanded.root?.text ?? "")
```

This example uses in-memory Data. The loader runs synchronously. An exact
UTF-8 URI match is required before the closure runs. The unrestricted
`XMLResourceResolver { ... }` delegates every decision to your closure.
Only your loader can opt into network access for document data. If it follows
redirects, check each destination there. Loader errors propagate as
`XMLError` or become `.streamIO`.

Use `let files = try XMLResourceResolver.files(in: directoryURL)` for a trusted
local directory. It opens regular files relative to the directory descriptor
and rejects symlinks below it. Use `files.using(catalog)` to consume a trusted
catalog. URI or system ID mappings run before destination checks. Catalog
delegation itself is outside those checks. Relative references use the mapped
document URI and XML Base. For XML parsed from memory, supply
`doc.resolvingXIncludes(baseURI: book, resolver: resolver)`.

The scoped document initializer rejects DOCTYPE. Scoped XInclude copies the
tree and supports whole root elements and UTF-8 text. It rejects XPointer,
fallback children and DTDs. A single expansion allows up to 256 references
and 32 nested loads. Cycles and policy violations throw `.externalResourceDenied`.

`try XMLSchema(resource: uri, kind: .xsd, resolver: files)` loads standalone
schemas and inlines simple top-level XSD and Relax NG includes with identical
root attributes. Imports with a location, redefinitions, Relax NG overrides
and external references are unsupported. DTD and Schematron inputs must be
self-contained. No process-wide loader is installed.

## Trusted native loading

`try doc.resolvingXIncludes(trustedBaseURL: documentURL)` expands includes in a
copy. Pass the original document's local file URL. Existing nodes still refer
to the original tree. `try XMLCatalog(trustedFileAt: catalogURL)` opens an
OASIS XML catalog without a DOCTYPE. Call `resolve(uri:)` or
`resolve(publicID:systemID:)` for private lookups. The catalog is never installed
globally or automatically applied to includes.

Use both operations only with trusted files and trusted dependencies. A local
entry URL does not confine referenced files to its directory. Catalogs may
delegate to other catalogs.

`doc.entity(named:)` returns a declaration snapshot without fetching external
content. Pass `parameter: true` for parameter entities. Use `element.baseURI`
for inherited XML Base and `XMLURI` for URI components, `resolving(_:)` and
`relative(to:)`.

## Editing local mappings and text entities

```swift
import XML2

var catalog = XMLCatalog()
catalog[.uri("urn:book")] = try XMLURI("file:///books/book.xml")
catalog[.systemID("urn:old")] = try XMLURI("urn:new")
catalog[.systemID("urn:old")] = nil

var entities = XMLEntityDeclarations()
entities["title"] = "Swift & XML"
let book = try entities.document(root: "book", contentXML: "<title>&title;</title>")
print(book.root?.text ?? "") // Swift & XML
```

Catalog subscripts read and write local overrides. Use `resolve` for the
effective lookup, including any trusted catalog file. Removing an override
restores the original lookup. No changes are written to disk.

Entity values are literal text. The `contentXML` argument is XML markup.
Change or remove declarations before building the next document. Existing
documents and their node handles keep their original values.

## Resolve an inherited XML Base

```swift
import XML2

let doc = try XMLDocument("<r xml:base='https://example.org/'><a xml:base='books/'/></r>")
if let base = doc.root?.childElements.first?.baseURI {
    let cover = try base.resolving("../images/cover.png")
    print(cover.string) // https://example.org/images/cover.png
}
```

## Read an entity declaration without loading its target

```swift
import XML2

let doc = try XMLDocument("<!DOCTYPE book [<!ENTITY cover SYSTEM 'urn:cover'>]><book/>")
print(doc.entity(named: "cover")?.systemID ?? "") // urn:cover
```

## See Also

- <doc:ReadingBooks>
