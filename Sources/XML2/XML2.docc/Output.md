# Serialize documents and fragments

Choose an encoding and borrow output bytes from ``XMLDocument`` or ``XMLNode``.

## Encoding and formatting

```swift
import XML2

let document = try XMLDocument("<items><item/></items>")
let bytes = try document.serialized(
    encoding: .utf8,
    options: [.prettyPrinted, .omitDeclaration, .expandEmptyElements]
)
let fragment = try document.root?.children.first?.node.serialized()
print(String(decoding: bytes, as: UTF8.self))
print(fragment?.count ?? 0)
```

Byte input and output accept `.utf8`, `.utf16`, `.isoLatin1` and `.ascii`.
Omit the input encoding for detection. The same encoding and serialization
options work with `serialize(into:encoding:options:)`. HTML uses native output
defaults when no options or encoding are specified. Declaration and empty-tag
options target XML. A node fragment retains its original namespace context, so
inherited namespace declarations may be needed when parsing it separately.

## Serializing into a buffer

```swift
import XML2

let document = try XMLDocument("<r/>")
var storage = ContiguousArray<UInt8>(repeating: 0, count: 1024)
var output = storage.mutableSpan
let count = try document.serialize(into: &output)
print(String(decoding: storage.prefix(count), as: UTF8.self))
```

The serializer copies from a temporary libxml2 buffer. An undersized destination
throws `XMLError.insufficientCapacity(required:)` before any writes. For an
automatically sized result, use `serialized()` to obtain Data.

Both documents and nodes provide `withSerializedBytes`. The closure receives
a borrowed `Span<UInt8>` into the temporary serializer buffer. It can return
a noncopyable result. The span cannot outlive the closure.

```swift
import XML2

let document = try XMLDocument("<r/>")
let reparsed = try document.withSerializedBytes { bytes throws(XMLError) in
    try XMLDocument(bytes: bytes)
}
print(reparsed.root?.name ?? "") // r
```

## Retry with the required capacity

```swift
import XML2

let doc = try XMLDocument("<book>Swift</book>")
var storage = ContiguousArray<UInt8>(repeating: 0, count: 4)
do {
    var output = storage.mutableSpan
    try doc.serialize(into: &output)
} catch XMLError.insufficientCapacity(let required) {
    storage = ContiguousArray(repeating: 0, count: required)
    var output = storage.mutableSpan
    try doc.serialize(into: &output)
}
print(String(decoding: storage, as: UTF8.self))
```

## See Also

- <doc:ReadingBooks>
