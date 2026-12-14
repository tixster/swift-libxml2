# Process streams

Choose between ``XMLReader``, ``XMLPushParser`` and ``XMLAsyncEvents``, then emit XML with ``XMLWriter``.

## Streaming XML

`XMLReader`, `XMLWriter` and `XMLPushParser` are noncopyable. `XMLEvent`
is a Sendable snapshot. Empty tags emit a start and an end event. Text and CDATA
can arrive in multiple callbacks. The streaming APIs handle XML and reject DTDs.

## Pull and write

```swift
import XML2

let reader = try XMLReader("<items><item id='1'>Swift</item></items>")
var writer = try XMLWriter(prettyPrinted: true)
if #available(anyAppleOS 27.0, *) {
    for try event in reader {
        try writer.write(event)
    }
} else {
    for result in reader.results {
        try writer.write(result.get())
    }
}
let bytes = try writer.finish()
print(String(decoding: bytes, as: UTF8.self))
```

Swift 6.4 supports throwing iteration through `Iterable` on Linux and Apple OS
27 or later. The XML2 target enables the experimental `Lifetimes` feature for
the iterator's borrowed span. Client targets need no extra flags. On all
supported systems, `reader.results` yields a single failure on error and then
ends. Use `try result.get()` to propagate it.

All loops and manual calls to `try reader.next()` share a forward-only cursor.
After `break`, the next read returns the following event. Declare the reader
with `var` for manual reads. A retained results view keeps the input alive.
Reading recursively from the input callback throws `XMLError.streamIO`.

For incremental input use `XMLReader(encoding:read:)`. Fill the supplied
`inout MutableSpan<UInt8>` and return the number of bytes written. Return zero
at EOF. A short read is allowed. The `bytes:` initializer takes an owned copy
because the reader can outlive the span. Data and String inputs keep the whole
input available in memory.

Use `startElement`, `writeAttribute`, `writeText` and `endElement` for direct
output. Close all elements before calling `finish()`. To stream the output,
pass a throwing `write:` closure to the writer initializer. Consume or copy its
`Span<UInt8>` before returning. With a sink, `finish()` flushes and returns
empty Data. Without a sink it returns the complete document. Memory usage
depends on the nesting depth and the largest individual write.

## Resume after a break

All views share a cursor. The results view emits at most one failure.

```swift
import XML2

var reader = try XMLReader("<r><item/>end</r>")
for result in reader.results {
    if case .startElement(let name, _, _) = try result.get(),
        name.localName == "item" { break }
}
if case .endElement(let name)? = try reader.next() {
    print(name.localName) // item
}
```
## Read two bytes at a time

Return zero only at EOF. Never call the reader recursively from its input callback.

```swift
import XML2

var input = "<r>🦊</r>".utf8.makeIterator()
let reader = try XMLReader { buffer in
    var count = 0
    while count < min(2, buffer.count), let byte = input.next() {
        buffer[count] = byte
        count += 1
    }
    return count
}
for result in reader.results {
    if case .text(let text) = try result.get() { print(text) }
}
```
## Write directly to a sink

Consume the borrowed bytes inside the callback. With a sink, `finish()` returns empty Data.

```swift
import XML2

var output: [UInt8] = []
var writer = try XMLWriter(write: { bytes in
    for i in bytes.indices { output.append(bytes[i]) }
})
try writer.startElement("book")
try writer.writeAttribute("id", value: "7")
try writer.writeText("A & B")
try writer.endElement()
try writer.finish()
print(String(decoding: output, as: UTF8.self)) // Contains A &amp; B
```
## SAX2 and incremental parsing

```swift
import XML2

var parser = try XMLPushParser { event in
    if case let .text(value) = event { print(value) }
}
for part in ["<r>Sw", "ift</r>"] {
    let bytes = ContiguousArray(part.utf8)
    try parser.feed(bytes.span)
}
try parser.finish()
```

A feed can end in the middle of a UTF-8 scalar. The parser borrows the bytes only
for that call. Finish once to check for truncated input. A throwing event handler
stops parsing. Callback errors of type `XMLError` pass through, other callback
errors become `XMLError.streamIO`.

## Async input

```swift
import XML2
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

let chunks = AsyncStream<Data> { stream in
    stream.yield(Data("<r>".utf8))
    stream.yield(Data("Swift</r>".utf8))
    stream.finish()
}
for try await event in XMLAsyncEvents(chunks) {
    if case .text(let value) = event { print(value) } // Swift
}
```

The iterator requests input on demand. It retains the current Data chunk and
feeds SAX2 up to 4096 bytes at a time. It checks cancellation between batches
and events. While waiting for input, cancellation also depends on the upstream
iterator. Stop iteration early to skip the remainder without validating it.

## See Also

- <doc:ReadingBooks>

## Scope opening and closing tags

```swift
import XML2

var writer = try XMLWriter()
try writer.element("library") { writer in
    try writer.writeAttribute("id", value: "1")
    try writer.element("book", text: "Swift & XML")
}
let bytes = try writer.finish()
let document = try XMLDocument(data: bytes)
precondition(document.root?[child: "book"]?.text == "Swift & XML")
```

The closure closes its element automatically. Balance manual calls to
`startElement` and `endElement` inside the closure. When the closure throws,
the writer closes any remaining tags in that scope if the output is still
writable. Bytes already written remain in the output.
