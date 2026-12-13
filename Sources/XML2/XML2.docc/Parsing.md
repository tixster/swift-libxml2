# Parse XML and HTML

Choose an input representation, inspect diagnostics and control recovery with ``XMLDocument``.

## Reading XML

```swift
import XML2

let document = try XML2::XMLDocument("""
    <books xmlns="urn:books">
        <book id="42"><title>Swift</title></book>
    </books>
    """)
let books = try document.elements(matching: "//b:book", namespaces: ["b": "urn:books"])
for book in books {
    print(book[attribute: "id"] ?? "", book.text)
}
let data = try document.serialized()
```

The Swift 6.4 module selector disambiguates XMLDocument when Foundation is also imported.
Use `init(data:)` or `init(bytes:)` with a byte span to preserve encoding detection.
String input always uses UTF-8. XML output defaults to UTF-8.

## Parsing and diagnostics

```swift
import XML2

let document = try XMLDocument(
    "<r>  <item><![CDATA[example]]></item>  </r>",
    options: [.removeBlankText, .mergeCDATA, .rejectDoctype]
) { diagnostic in
    print(diagnostic.severity, diagnostic.line, diagnostic.column, diagnostic.message)
}
```

| Option | Format | Effect |
| --- | --- | --- |
| `.removeBlankText` | XML, HTML | Let libxml2 discard blank text nodes. This can change meaningful whitespace. |
| `.mergeCDATA` | XML | Convert CDATA sections to text. |
| `.recover` | XML | Request a partial tree on malformed input. Recovery can still fail. |
| `.rejectDoctype` | XML | Stop at the DOCTYPE declaration, including during recovery. |
| `.noImpliedElements` | HTML | Suppress implied elements such as html and body. |
| `.noDefaultDoctype` | HTML | Skip the default document type declaration. |

Options for the other format are ignored. Both readers request NONET.
The wrapper does not enable external DTD loading or entity substitution.
XML parsing also requests NO_XXE on libxml2 2.13 and newer.

The optional synchronous callback receives diagnostic snapshots before the
initializer returns or throws. Each parser has its own collector. With libxml2
before 2.13, HTML supplies only the last available diagnostic. Errors generated
by the wrapper have domain and code zero. Parsing failures still throw
`XMLError.parse(message:line:column:)`.

## Reading HTML

```swift
import XML2

let page = try XMLDocument("<article><a href='/docs'>Docs</a></article>", format: .html)
for article in try page.elements(matching: "//article") {
    let links = try article.elements(matching: ".//a")
    print(links.compactMap { $0[attribute: "href"] })
}
```

HTML uses libxml2's recovery rules.

## See Also

- <doc:ReadingBooks>
