# swift-libxml2

[![CI](https://github.com/tixster/swift-libxml2/actions/workflows/ci.yml/badge.svg)](https://github.com/tixster/swift-libxml2/actions/workflows/ci.yml)
[![Documentation](https://github.com/tixster/swift-libxml2/actions/workflows/docs.yml/badge.svg)](https://tixster.github.io/swift-libxml2/)
[![Swift 6.4+](https://img.shields.io/badge/Swift-6.4%2B-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-Apple%20%7C%20Linux%20%7C%20Windows%20%28experimental%29-blue)](#installation)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen)](Package.swift)

A Swift 6 wrapper around [libxml2](https://gnome.pages.gitlab.gnome.org/libxml2/).
Use `XML2` to parse XML and HTML, find elements with CSS selectors or XPath,
edit a document tree, validate a schema or process XML one event at a time.

[API reference](https://tixster.github.io/swift-libxml2/) · [Development checks](DEVELOPMENT.md)

## Installation

The examples use the API on `main`. Add the package to `Package.swift` and
link the `XML2` product to your target.

```swift
dependencies: [
    .package(url: "https://github.com/tixster/swift-libxml2.git", from: "1.0.0")
]
```

```swift
.target(
    name: "MyApp",
    dependencies: [.product(name: "XML2", package: "swift-libxml2")]
)
```

| Platform | Requirements |
| --- | --- |
| macOS, iOS, tvOS, watchOS, visionOS | Xcode SDK with libxml2 and a Swift 6.4 toolchain |
| Ubuntu / Debian | `sudo apt-get install libxml2-dev pkg-config` |
| Windows x64 (experimental) | MSVC, Windows SDK and [vcpkg setup](DEVELOPMENT.md#windows-x64) |

## Quick start

### Read XML

Use `[child:]` for the first direct child and `children(named:)` for all
matching children. Both match unqualified names by default. Pass
`namespaceURI:` for elements in a namespace.

```swift
import XML2

let xml = """
    <library>
      <book id="42"><title>Swift &amp; XML</title><price>12.50</price></book>
      <book id="43"><title>XPath</title><price>9.00</price></book>
    </library>
    """
let document = try XMLDocument(xml, options: [.rejectDoctype])
if let book = document.root?[child: "book"] {
    let id = book.attribute("id", as: Int.self)
    let price = book.childValue("price", as: Double.self)
    precondition(id == 42 && price == 12.5)
}

let titles = try document.elements(matching: "/library/book/title").texts
let total = try document.xpathNumber("sum(/library/book/price)")
print(titles, total) // ["Swift & XML", "XPath"] 21.5
```

Typed reads return `nil` for missing or malformed values. XPath helpers
such as `xpathNumber` throw if the expression returns a different type.

### Select HTML and resolve links

```swift
import XML2

let page = try XMLDocument(
    html: """
        <head><title>Books</title><base href="/catalog/"></head>
        <body><article class="book">
          <h2>Swift   &amp; XML</h2><a href="swift">Read</a>
        </article></body>
        """,
    baseURI: XMLURI("https://example.org/books")
)

for book in try page.select("article.book") {
    guard let title = try book.selectFirst("h2")?.normalizedText,
          let link = try book.selectFirst("a[href]")?.resolvedURI(for: "href")
    else { continue }
    print(title, link) // Swift & XML https://example.org/catalog/swift
}
```

Use `page.title`, `page.meta("description")`, `page.canonicalURL`, `page.links`
and `page.images` for common page data. Resolving a link uses the first
`<base href>` and the supplied page URI without fetching the resource.

The [HTML guide](Sources/XML2/XML2.docc/HTML.md) lists the supported CSS
subset, including tags, IDs, classes, attribute filters, descendant and
child combinators, and groups. Unsupported syntax such as pseudo-classes
throws `XMLError.invalidSelector`.

### Build and edit XML

```swift
import XML2

let library = try XMLDocument(root: "library")
if let root = library.root {
    let book = try root.appendElement("book") { book in
        try book.setAttribute("id", value: "42")
        try book.appendElement("title", text: "Swift & XML")
    }
    try book[child: "title"]?.setText("Swift & XPath")
}
print(try library.xmlString(options: [.prettyPrinted]))
```

Pass literal text to the editing methods. The serializer escapes it.
For a fragment, use `innerXML()` or `innerHTML()` to get the contents,
and `outerXML()` or `outerHTML()` to include the element itself.

### Stream XML

Count opening tags without building a tree. The reader visits nested
elements at every depth.

```swift
import XML2

let xml = "<library><book>Swift</book><book>XML</book></library>"
let reader = try XMLReader(xml)
var count = 0
for result in reader.results {
    if case .startElement(let name, _, _) = try result.get(),
        name.localName == "book" {
        count += 1
    }
}
precondition(count == 2)
print("\(count) books")
```

On Linux and Apple OS 27 or later, use `for try event in reader` for direct
throwing iteration. The reader is single-pass. A new loop resumes at the
current position.

## Features

| Guide | What you can do |
| --- | --- |
| [Parsing](Sources/XML2/XML2.docc/Parsing.md) | Read XML or HTML from String, Data or `Span<UInt8>`. Choose an encoding, recover malformed input and collect line and column diagnostics. |
| [HTML and CSS selectors](Sources/XML2/XML2.docc/HTML.md) | Select elements, read metadata, resolve links, normalize text and edit classes. |
| [DOM](Sources/XML2/XML2.docc/Trees.md) | Read typed values, navigate siblings and ancestors, traverse lazily, and copy, move, unwrap or detach subtrees. |
| [XPath 1.0](Sources/XML2/XML2.docc/Queries.md) | Evaluate node sets and scalar results. Reuse compiled expressions and contexts with variables, prefix bindings and Swift functions. |
| [Streaming](Sources/XML2/XML2.docc/Streams.md) | Pull events with XMLReader, feed SAX2 chunks to XMLPushParser, consume asynchronous Data or write nested elements with `XMLWriter.element` and custom I/O. |
| [Serialization](Sources/XML2/XML2.docc/Output.md) | Format documents and fragments, select output encodings, fill a MutableSpan or borrow serialized bytes in a callback. |
| [Validation](Sources/XML2/XML2.docc/Validation.md) | Validate against DTD, XML Schema, Relax NG and optional Schematron rules. Inspect structured diagnostics. |
| [Canonical XML and XPointer](Sources/XML2/XML2.docc/Matching.md) | Canonicalize a document or XPath selection with C14N 1.0, exclusive 1.0 or 1.1. Resolve IDs, element paths and supported ranges. |
| [Matching](Sources/XML2/XML2.docc/Matching.md#streaming-patterns-and-token-grammars) | Match paths in a tree or stream, test XML Schema regular expressions and run token automata. |
| [Resources](Sources/XML2/XML2.docc/Resources.md) | Resolve URIs and XML Base, expand XInclude, map catalog identifiers, declare entities and control file or custom resource loading. |

## Ownership and external resources

`XMLDocument` is noncopyable. Elements keep the shared tree alive. Keep live
handles within one concurrency domain and pass owned events or serialized
bytes between tasks.

For untrusted XML, use `.rejectDoctype`. Limit external dependencies with
`XMLResourceResolver`. Use trusted file initializers only when you trust the
entire dependency graph. Check `XMLFeature.isAvailable` for optional modules.

## Testing and documentation

```sh
swift test
swift test -c release
Scripts/docs.sh
```

The documentation script builds DocC, checks public symbols and parameters,
and runs the Swift examples from every guide. See [DEVELOPMENT.md](DEVELOPMENT.md) for
benchmarks, randomized tests and platform checks.
