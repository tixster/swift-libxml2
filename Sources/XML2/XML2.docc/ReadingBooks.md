# Read a book list

Use XPath and a forward-only reader to count books in the same XML input.

## Build and run the example

Add the SwiftPM product `XML2` to an executable target using Swift 6.4.
Paste the example into `main.swift`. The output is `2 books`.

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

## Choose a traversal

The XPath query returns direct children of the library. The reader counts
every opening book tag in the stream. If the input contains nested books,
track depth or match the path using ``XMLPattern``.

The reader's results view works on every supported deployment target.
On Linux and Apple OS 27 or later, use `for try event in reader` to
propagate errors directly. Both interfaces share one cursor.

## Manage ownership

``XMLDocument`` is noncopyable. Retaining an element keeps its tree alive.
Use ``XMLDocument/descendantElements`` to visit elements in document order.
An iterator stops after a structural edit. Store a list of handles before
editing if the operation must visit all original children.

Keep live nodes within one concurrency domain. Send owned ``XMLEvent``
values or serialized bytes between tasks. Borrowed spans from the serializer
are valid only inside the callback.
