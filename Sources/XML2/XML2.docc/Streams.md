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
#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif
import XML2

func read<S: AsyncSequence>(_ chunks: S) async throws where S.Element == Data {
    for try await event in XMLAsyncEvents(chunks) {
        if case let .startElement(name, _, _) = event { print(name.localName) }
    }
}
```

The iterator requests input on demand. It retains the current Data chunk and
feeds SAX2 up to 4096 bytes at a time. It checks cancellation between batches
and events. While waiting for input, cancellation also depends on the upstream
iterator. Stop iteration early to skip the remainder without validating it.

## See Also

- <doc:ReadingBooks>
