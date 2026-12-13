# Run XPath queries

Reuse ``XPathExpression`` and ``XPathContext`` with variables and extension functions.

## XPath 1.0

`xpath(_:namespaces:)` on a document or element returns an `XPathResult`.
Use `.string`, `.boolean`, `.number` or `.nodes` to match the expression type.
A node set can include a document marker, live XML nodes, and snapshots of
attributes and namespace bindings. The convenience method `elements(matching:)`
filters node sets to elements and throws `XMLError.expectedNodeSet` for scalar
results. Bind an explicit prefix for default namespaces.

```swift
import XML2

let document = try XMLDocument("""
    <books xmlns="urn:books"><book price="42">Swift</book></books>
    """)
let query = try XPathExpression("count(//b:book[@price >= $minimum])")
var context = try document.xpathContext(namespaces: ["b": "urn:books", "f": "urn:functions"])
try context.setVariable("minimum", to: .number(30))
if case let .number(count) = try context.evaluate(query) {
    print(count)
}

try context.registerFunction("twice", namespaceURI: "urn:functions") { arguments in
    guard arguments.count == 1, case let .number(value) = arguments[0] else {
        throw XMLError.invalidXPathFunction("twice")
    }
    return .number(value * 2)
}
let doubled = try context.evaluate("f:twice($minimum)")
print(doubled == .number(60)) // true
```

`XPathExpression` and `XPathContext` are noncopyable. Reuse an expression across
documents and a context across queries on its original document or element.
A context retains the tree. Contexts with registered functions cache a private
copy of the most recently evaluated compiled expression to isolate namespace bindings.

Pass variable names without the dollar sign. Bind scalar values with
`setVariable(_:to:namespaceURI:)` and same-document nodes with
`setVariable(_:nodes:namespaceURI:)`. Rebinding replaces the previous value.
Use `removeVariable(_:namespaceURI:)` to clear it. Swift functions borrow
`Span<XPathScalar>` and return a scalar. Convert node sets with XPath
`string()`, `number()` or `boolean()` before calling them. A thrown error
or a non-scalar argument produces `XMLError.invalidXPathFunction`.

## Filter by attribute

Use a relative path such as `./title` to search inside one result.

```swift
import XML2

let doc = try XMLDocument("<books><book id='7'><title>Swift</title></book></books>")
for book in try doc.elements(matching: "//book[@id='7']") {
    let titles = try book.elements(matching: "./title")
    print(titles.map(\.text)) // ["Swift"]
}
```
## Read scalar results

`elements(matching:)` expects a node set. Use `xpath` for numbers, strings and booleans.

```swift
import XML2

let doc = try XMLDocument("<cart><item price='9'/><item price='4'/></cart>")
if case .number(let total) = try doc.xpath("sum(//item/@price)") {
    print(total) // 13.0
}
if case .string(let price) = try doc.xpath("string(//item[1]/@price)") {
    print(price) // 9
}
if case .boolean(let found) = try doc.xpath("boolean(//item[@price > 5])") {
    print(found) // true
}
```
## Query a default namespace

Give the default namespace an explicit prefix in XPath.

```swift
import XML2

let doc = try XMLDocument("<books xmlns='urn:books'><book>Swift</book></books>")
let books = try doc.elements(matching: "//b:book", namespaces: ["b": "urn:books"])
print(books.map(\.text)) // ["Swift"]
```
## Reuse a compiled query

Pass the variable name without `$`. Rebinding replaces its previous value.

```swift
import XML2

let doc = try XMLDocument("<r><n>4</n><n>8</n></r>")
let query = try XPathExpression("count(//n[. >= $minimum])")
var context = try doc.xpathContext()
for limit in [3.0, 6.0] {
    try context.setVariable("minimum", to: .number(limit))
    if case .number(let count) = try context.evaluate(query) {
        print(count) // 2.0, then 1.0
    }
}
try context.removeVariable("minimum")
```
## Bind nodes from the same document

```swift
import XML2

let doc = try XMLDocument("<r><n>4</n><n>8</n></r>")
var context = try doc.xpathContext()
let nodes = try doc.elements(matching: "//n").map(\.node)
try context.setVariable("items", nodes: nodes)
let result = try context.evaluate("sum($items)")
print(result == .number(12)) // true
```
## Register a Swift function

Arguments arrive as a borrowed `Span<XPathScalar>`. Convert node sets with `number()`, `boolean()` or `string()` first.

```swift
import XML2

let doc = try XMLDocument("<price>21</price>")
var context = try doc.xpathContext(namespaces: ["f": "urn:functions"])
try context.registerFunction("twice", namespaceURI: "urn:functions") { args in
    guard args.count == 1, case .number(let n) = args[0] else {
        throw XMLError.invalidXPathFunction("twice")
    }
    return .number(n * 2)
}
let result = try context.evaluate("f:twice(number(/price))")
print(result == .number(42)) // true
```
## See Also

- <doc:ReadingBooks>

## Read one result

On a document or element, `firstElement(matching:)` skips non-element items
and returns nil for an empty selection. The XPath engine still evaluates
the full expression. The scalar helpers require the matching XPath type.
Use an explicit XPath conversion when selecting text or testing presence.

```swift
import XML2

let doc = try XMLDocument("<items><item id='1'>Swift</item></items>")
if let item = try doc.firstElement(matching: "/items/item") {
    let name = try item.xpathString("string(.)")
    let hasID = try item.xpathBool("boolean(@id)")
    let count = try doc.xpathNumber("count(/items/item)")
    precondition(name == "Swift" && hasID && count == 1)
}
```
