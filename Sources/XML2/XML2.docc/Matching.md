# Canonicalize and match XML

Select canonical bytes, address ranges and match element paths with ``XMLPattern``.

## Canonical XML, pointers and matching

```swift
import XML2

let doc = try XMLDocument("<items><book xml:id='first'>Swift</book></items>")
let bytes = try doc.canonicalized(mode: .exclusive1_0)
let nodes = try doc.xPointer("element(/1/1)")
let books = try XMLPattern("items/book")
let title = try XMLRegularExpression("[A-Z][a-z]+")
if let book = doc.root?.children.first, try books.matches(book) {
    print(try title.matches("Swift"))
}
print(bytes.count, nodes.count)
```

Canonicalization returns UTF-8 Data for the current XML tree. Choose
`.version1_0` (default), `.version1_1` or `.exclusive1_0`. Set `withComments`
to retain comments. Only exclusive mode accepts `inclusivePrefixes`, including
`"#default"`. Resolve includes and prepare the tree before canonicalizing.

For selective C14N, `canonicalized(selecting:namespaces:)` uses the exact XPath
node set. Include descendants, attributes and namespaces explicitly when
selecting a subtree. An empty set produces empty Data. Scalar XPath results
throw `.expectedNodeSet`.

```swift
import XML2

let doc = try XMLDocument("<r><book id='1'>Swift</book></r>")
let selected = try doc.canonicalized(
    selecting: "//book/descendant-or-self::node() | //book//@* | //book//namespace::*"
)
print(String(decoding: selected, as: UTF8.self))
```

Pass XPointer expressions without a leading `#`. Use `xPointer(_:)` for node
sets. Check `XMLFeature.xPointerRanges.isAvailable` before using
`doc.xPointerRanges("xpointer(/r/a/range-to(/r/b))")`. Support is probed at
runtime. Each range retains its endpoint nodes and reports raw libxml2
indices. A whole-node endpoint uses -1. Text positions are not Swift
String indices. Unsupported features throw `XMLError.unavailableFeature`.

## Streaming patterns and token grammars

Patterns accept a prefix-to-URI dictionary. Calling `stream()` consumes a
compiled pattern. Pass every event in order. A match is reported on the
opening tag. This stream matches element paths only.

```swift
import XML2

var stream = try XMLPattern("/items/book").stream()
let reader = try XMLReader("<items><book/><book/></items>")
for result in reader.results {
    let event = try result.get()
    if try stream.push(event) { print(event) }
}
```

`XMLRegularExpression.matches(_:)` uses XML Schema syntax for a complete
string. For progressive execution, `XMLAutomata` compiles a token grammar
into a libxml2 regular expression. Each push supplies one complete token.
An omitted token defines an epsilon transition.

```swift
import XML2

let grammar = try XMLAutomata(accepting: [2], transitions: [
    .init(from: 0, to: 1, token: "title"),
    .init(from: 1, to: 2, token: "chapter"),
    .init(from: 2, to: 2, token: "chapter"),
])
var matcher = try grammar.makeMatcher()
_ = try matcher.push("title")
_ = try matcher.push("chapter")
let accepted = try matcher.finish()
print(accepted) // true
```

Each matcher retains the compiled grammar independently. `.accepting` means
the sequence could end here. `.incomplete` requires more input. After
`.rejected`, call `finish()` to return false. A finished matcher cannot be reused.

## Resolve an ID and inspect a range

```swift
import XML2

let doc = try XMLDocument("<r><a xml:id='first'>One</a><b>Two</b></r>")
if XMLFeature.xPointer.isAvailable {
    let nodes = try doc.xPointer("first")
    print(nodes.first?.element?.text ?? "") // One
}
if XMLFeature.xPointerRanges.isAvailable {
    for range in try doc.xPointerRanges("xpointer(/r/a/range-to(/r/b))") {
        print(range.start.name ?? "", range.end.name ?? "") // a b
    }
}
```

## See Also

- <doc:ReadingBooks>
