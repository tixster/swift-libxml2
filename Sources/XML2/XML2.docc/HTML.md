# Select and edit HTML

Find page content with CSS selectors, resolve links and edit the same tree.

## Select content

```swift
import XML2

let page = try XMLDocument(
    html: """
    <html><head>
      <title>Library</title>
      <base href="/books/">
      <meta name="description" content="New books">
      <link rel="canonical" href="index.html">
    </head><body>
      <div id="catalog"><p class="card"><a href="swift"> Swift </a></p></div>
    </body></html>
    """,
    baseURI: XMLURI("https://example.org/home")
)
let links = try page.select("#catalog .card > a[href]")
precondition(links.attributeValues("href") == ["swift"])
let location = try links.first?.resolvedURI(for: "href")
precondition(location?.string == "https://example.org/books/swift")
if let title = page.title, let description = page.meta("description") {
    print(title, description)
}
```

The CSS subset translates to XPath 1.0. Document searches include the root.
Queries on an element start below it, and every part of the selector is scoped
to that subtree. Groups return unique elements in document order.
Use `selectFirst` for a single optional match.

| Syntax | Meaning |
| --- | --- |
| `*`, `article`, `article.card.featured`, `#catalog` | Universal, local name, class tokens and ID |
| `[href]`, `[type="text"]` | Attribute presence and exact value |
| `[href^="/"]`, `[src$=".jpg"]`, `[href*="book"]` | Prefix, suffix and substring |
| `[rel~=next]`, `[lang\|=en]` | Whitespace token and language prefix |
| `div a`, `div > a`, `h1, h2` | Descendant, direct child and selector list |

Use quoted strings for values that are not identifiers. Pseudo-classes,
sibling combinators, CSS escapes and namespace prefixes are unsupported
and throw `XMLError.invalidSelector`. HTML selectors use lowercase tag and
attribute names. IDs, classes and attribute values are case-sensitive.
Type selectors match local names across namespaces. Attribute selectors
match unqualified attributes. Use XPath with prefix bindings for namespace
constraints.

## Read a page

HTML documents expose `head`, `body`, `title`, `links` (anchors with an href)
and `images`. Use `meta(_:)` for a name or `meta(property:)` for a property
such as `og:image`. The canonical link is available as `canonicalURL`, an
optional ``XMLURI``. Relative references use the first HTML base href and
the supplied source URI. XML uses inherited xml:base. Resolving a URI
does not load its resource. Missing attributes and unresolved relative
references yield nil.

The `texts` property collects full descendant text for each element.
`trimmedText` removes leading and trailing whitespace. `normalizedText`
also collapses whitespace inside the string. Neither inserts separators
between adjacent tags. `isEmpty` checks for any child node, including
comments, while `hasText` looks for non-whitespace content.

## Edit a selection

```swift
import XML2

let page = try XMLDocument(html: "<div><span><b class='old'>draft</b></span></div>")
if let label = try page.selectFirst("div b.old") {
    try label.removeClass("old")
    try label.addClass("published")
    try label.setText("Swift & XML")
    try label.closest(named: "span")?.unwrap()
    print(try label.parent?.innerHTML() ?? "")
}
```

Use `innerHTML()` or `innerXML()` for the child nodes, including mixed text.
The outer variants include the enclosing element. These methods select
the requested syntax independently of the parser. XML fragments retain
the current namespace context.

Removing or replacing content preserves existing handles to detached nodes.
Unwrapping promotes the children and leaves the wrapper empty. Text may be
copied during promotion. The root cannot be removed or unwrapped.
