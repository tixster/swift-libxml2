# swift-libxml2

[![CI](https://github.com/tixster/swift-libxml2/actions/workflows/ci.yml/badge.svg)](https://github.com/tixster/swift-libxml2/actions/workflows/ci.yml)
[![Documentation](https://github.com/tixster/swift-libxml2/actions/workflows/docs.yml/badge.svg)](https://tixster.github.io/swift-libxml2/documentation/xml2/)
[![Swift 6.4+](https://img.shields.io/badge/Swift-6.4%2B-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-Apple%20%7C%20Linux%20%7C%20Windows%20%28experimental%29-blue)](#installation)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen)](Package.swift)

A Swift 6.4 wrapper around [libxml2](https://gnome.pages.gitlab.gnome.org/libxml2/).
Use the `XML2` module to parse XML and HTML, edit a document tree, query it with
XPath, validate a schema or process an XML stream one event at a time.

[API reference](https://tixster.github.io/swift-libxml2/documentation/xml2/) · [Guides](Sources/XML2/XML2.docc/XML2.md) · [Development checks](DEVELOPMENT.md)

## Installation

Add the package to `Package.swift` and link the `XML2` product. The examples
track `main` until a versioned release is available.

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

Query a tree or count opening tags as the reader advances. Both examples
use the same input so you can compare their results.

```swift
import XML2

let xml = "<library><book>Swift</book><book>XML</book></library>"
let document = try XMLDocument(xml, options: [.rejectDoctype])
let books = try document.elements(matching: "/library/book")
precondition(books.map(\.text) == ["Swift", "XML"])

let reader = try XMLReader(xml)
var count = 0
for result in reader.results {
    if case .startElement(let name, _, _) = try result.get(),
        name.localName == "book" {
        count += 1
    }
}
precondition(count == books.count)
print("\(count) books")
```

On Linux and Apple OS 27 or later, use `for try event in reader` for direct
throwing iteration. The reader is single-pass. A new loop resumes at the
current position.

## Features

| Guide | What you can do |
| --- | --- |
| [Parsing](Sources/XML2/XML2.docc/Parsing.md) | Read XML or HTML from String, Data or `Span<UInt8>`. Choose an encoding, recover malformed input and collect line and column diagnostics. |
| [DOM](Sources/XML2/XML2.docc/Trees.md) | Build and edit namespaced trees, inspect attributes, text, comments and CDATA, traverse lazily, copy, move, replace or detach subtrees. |
| [XPath 1.0](Sources/XML2/XML2.docc/Queries.md) | Evaluate node sets and scalar results. Reuse compiled expressions and contexts with variables, prefix bindings and Swift functions. |
| [Streaming](Sources/XML2/XML2.docc/Streams.md) | Pull events with XMLReader, feed SAX2 chunks to XMLPushParser, consume asynchronous Data or emit XML through XMLWriter and custom I/O. |
| [Serialization](Sources/XML2/XML2.docc/Output.md) | Format documents and fragments, select output encodings, fill a MutableSpan or borrow serialized bytes in a callback. |
| [Validation](Sources/XML2/XML2.docc/Validation.md) | Validate against DTD, XML Schema, Relax NG and optional Schematron rules. Inspect structured diagnostics. |
| [Canonical XML and XPointer](Sources/XML2/XML2.docc/Matching.md) | Canonicalize a document or XPath selection with C14N 1.0, exclusive 1.0 or 1.1. Resolve IDs, element paths and supported ranges. |
| [Matching](Sources/XML2/XML2.docc/Matching.md#streaming-patterns-and-token-grammars) | Match paths in a tree or stream, test XML Schema regular expressions and run token automata. |
| [Resources](Sources/XML2/XML2.docc/Resources.md) | Resolve URIs and XML Base, expand XInclude, map catalog identifiers, declare entities and control file or custom resource loading. |

## Building XML

```swift
import XML2

let library = try XMLDocument(root: "library")
if let book = try library.root?.appendElement("book") {
    try book.setAttribute("id", value: "42")
    try book.appendText("Swift & XML")
}
let bytes = try library.serialized(options: [.prettyPrinted])
print(String(decoding: bytes, as: UTF8.self))
```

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
and runs the quick-start example. See [DEVELOPMENT.md](DEVELOPMENT.md) for
benchmarks, randomized tests and platform checks.
