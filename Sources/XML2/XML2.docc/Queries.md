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

## See Also

- <doc:ReadingBooks>
