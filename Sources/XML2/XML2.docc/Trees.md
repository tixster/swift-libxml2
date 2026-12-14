# Build and edit a tree

Create namespaced elements and edit mixed content while keeping ``XMLNode`` handles valid.

## Building XML

```swift
import XML2

let document = try XMLDocument(root: "books", namespace: .init(uri: "urn:books"))
if let root = document.root {
    let book = try root.appendElement("book")
    try book.setAttribute("id", value: "42")
    try book.setAttribute("lang", value: "en", namespace: .init(prefix: "m", uri: "urn:meta"))
    try book.appendText("Swift & XML")
    try book.appendComment("example")
    try book.appendCDATA("<sample/>")
}
let xml = try document.serialized()
print(String(decoding: xml, as: UTF8.self))
```

Supply local names and literal values. The serializer escapes text and attributes.
New elements inherit the default namespace when one is in scope. Namespaced
attributes require a prefix. A new element can shadow a prefix, but setting an
attribute with a conflicting prefix throws. Comments containing `--` or ending
in `-`, CDATA containing `]]>`, and illegal XML 1.0 characters are rejected.

Elements share the live tree. Updates are visible through previously acquired
handles. Adjacent text additions can return the same node. Attribute snapshots
and arrays of query results do not update automatically.

## Copying and inserting subtrees

Use `element.clone()` or `node.clone()` for a detached copy owned by the
same document. Passing `deep: false` keeps an element's attributes and
namespaces but omits its children. Use `try element.asDocument()` for a
separate XML document. References that require the original DTD are rejected.

```swift
import XML2

let list = try XMLDocument(root: "list")
let item = try list.root!.appendElement("item")
let template = try item.clone(deep: false)
try template.rename(to: "summary")
let inserted = try item.insertBefore(template)
try inserted.appendText("Overview")
```

Both `insertBefore(_:)` and `insertAfter(_:)` insert a deep copy beside a
node with an element parent. Edit the returned handle to change the inserted
content. Use `try item.copyAttributes(to: destination)` to copy only attributes.
For diagnostics, `item.node.path` reflects the current tree and
`item.node.lineNumber` reports the source line when available.

Use `try item.copyAttribute("id", to: destination)` to copy one explicit
attribute. It returns false when absent. Use `try item.copyChildren(to: destination)`
to append the original sequence of text, elements, comments and other child
nodes as independent copies. To create a processing instruction, call
`try item.appendProcessingInstruction("style", data: "compact")`.

## Reusing mixed content

```swift
import XML2

let fragment = try XMLDocumentFragment()
try fragment.appendText("Read ")
let link = try fragment.appendElement("link")
try link.appendText("more")
let page = try XMLDocument(root: "page")
try page.root?.appendChildren(fragment)
```

Fragments own their nodes. Both `appendChildren(fragment)` and
`appendChildren(fragment.childNodes)` append deep copies in order.
Use `try page.setRoot(link)` to install a copy as the new root. Existing
handles to the old root remain usable.

Use `setNamespace(_:)` to select a binding or pass nil to remove it.
Conflicting local declarations are rejected. Changing the default preserves
the previous default for descendants. To combine two adjacent text siblings,
call `try first.mergeText(with: second)`. The second node is detached and
its handle still reads the original text.

## Navigating the DOM

`childElementCount` counts only immediate elements. `node.isBlank` identifies
whitespace content. `language` and `preservesWhitespace` inherit the nearest
`xml:lang` and `xml:space` settings. An unspecified whitespace policy returns nil.

Use `namespaceDeclarations` for local declarations and `inScopeNamespaces`
for visible explicit bindings after shadowing. Look up a binding using
`namespace(forPrefix:)` or `namespace(forURI:)`. A nil prefix selects the default.

Use `[child:]` for the first immediate match or `children(named:)` for all
matches in document order. Both lookups match unqualified elements by default.
For a prefixed or default namespace, pass its URI with the local name.

```swift
import XML2

let library = try XMLDocument("""
    <library xmlns:m="urn:meta">
      <book id="42"><m:title>Swift</m:title></book>
      <book id="43"><m:title>XML</m:title></book>
    </library>
    """)
if let root = library.root {
    let first = root[child: "book"]
    let title = first?[child: "title", namespaceURI: "urn:meta"]?.text
    let ids = root.children(named: "book").compactMap { $0[attribute: "id"] }
    precondition(title == "Swift" && ids == ["42", "43"])
}
```

`children` returns elements only. Use `childNodes` on a document, element or node
to preserve mixed content in document order. Nodes expose `parent` (an element),
`previousSibling`, `nextSibling` and an optional `element` view.

```swift
import XML2

let document = try XMLDocument("""
    <p xmlns:x="urn:example" x:id="7">Hello <b>Swift</b>!</p>
    """)
if let root = document.root {
    print(root[attribute: "id", namespaceURI: "urn:example"] ?? "")
    for node in root.childNodes {
        print(node.kind, node.text)
    }
}
```

`attributes` contains snapshots of explicit attributes. `namespaceDeclarations`
lists bindings declared on the current element. The default namespace does not
apply to unprefixed attributes. DTDs and entity references are leaves during traversal.

## Lazy traversal

Use `childNodeSequence` for direct children of any kind or `childElements`
for just the immediate elements. Both support `first` and `isEmpty`.
For a depth-first walk, use `descendantNodes` or `descendantElements`.

```swift
import XML2

let document = try XMLDocument("<p>Hello <b>Swift</b></p>")
for element in document.descendantElements where element.name == "b" {
    print(element.text)
}
```

A document walk includes the root element. A walk starting at an element
excludes that element. Iterators follow tree links with constant auxiliary
storage and retain the tree after the document goes out of scope.
Appending, moving, replacing or removing nodes anywhere in the same tree
ends active iterations. A fresh iterator sees the updated tree. Use the
`children` or `childNodes` arrays to keep a list of handles while editing.

## Editing subtrees

```swift
import XML2

let document = try XMLDocument("<r><item/><archive/></r>")
if let root = document.root, let item = root.children.first, let archive = root.children.last {
    let moved = try item.node.move(to: archive)
    let duplicate = try moved.copy(to: root)
    let label = try archive.appendComment("archived")
    try duplicate.replace(withCopyOf: label)
    try label.remove()
}
```

- `remove()` detaches the subtree. Repeated removal is safe. Detached nodes
  remain allocated until reattached or the shared tree is released.
- `copy(to:)` appends a deep copy. `replace(withCopyOf:)` installs a deep copy
  at the original position and detaches the old subtree.
- `move(to:)` preserves node identity within a document except when text merges.
  Across documents it copies first and detaches the original. Use the returned
  node for subsequent edits in the destination.
- Cycles, DTD edits and removing or moving a document root are rejected. A root
  can be replaced by an element. Copying or moving between documents rejects
  subtrees containing entity references that depend on the source DTD.

## Ownership

Use `let copy = try document.clone()` to make an independent copy of the
entire XML or HTML document. The copy preserves the source URI and includes
comments and processing instructions outside the root. Detached nodes stay
with the original tree.

`XMLDocument` is noncopyable. Use `borrowing XMLDocument` for read-only function
parameters and `consuming XMLDocument` to transfer ownership. Elements are copyable
and retain the shared C tree, so XPath results remain valid after the document goes
out of scope. The last reference releases the tree.
Keep documents, elements, DOM iterators, parser cursors and native schema
handles within one concurrency domain. Noncopyable ownership alone cannot
exclude aliases held by live DOM nodes. Transfer owned values such as
`XMLEvent`, `XMLAttribute`, `XMLDiagnostic` and serialized Data between tasks.
`XMLAsyncEvents` is Sendable when its upstream sequence is Sendable. Each
iterator owns mutable state and should be advanced by one task at a time.

## Remove selected children while keeping their handles

```swift
import XML2

let doc = try XMLDocument("<r><old/><keep/><old/></r>")
if let root = doc.root {
    let original = root.children
    for child in original where child.name == "old" {
        try child.node.remove()
    }
    print(root.children.map(\.name)) // ["keep"]
    print(original.count) // 3
}
```

## See Also

- <doc:ReadingBooks>

## Find and edit content

Use `firstDescendant(named:)` to stop at the first match or `descendants(named:)`
to collect every match. A document search includes its root. An element search
starts below that element. For lazy filtering, use `descendantElements.named(_:)`.
HTML tag names follow the spelling stored by the parser, typically lowercase.
Class tokens and IDs are case-sensitive.

```swift
import XML2

let page = try XMLDocument("""
    <main id="catalog"><p class="card featured">Swift <b>6</b></p></main>
    """, format: .html)
if let catalog = page.descendantElements.first(withID: "catalog") {
    for card in catalog.descendantElements.withClass("card") {
        precondition(card.ownText == "Swift " && card.text == "Swift 6")
        print(try card.serializedString())
    }
}
```

Use a closure to build nested content. The child is attached before the
closure runs, so edits survive a thrown error. The text overload validates
the complete child before attaching it.

```swift
import XML2

let document = try XMLDocument(root: "library")
if let library = document.root {
    let book = try library.appendElement("book") { book in
        try book.appendElement("price", text: "12.5", attributes: ["id": "42"])
    }
    let id = book[child: "price"]?.attribute("id", as: Int.self)
    let price = book.childValue("price", as: Double.self)
    precondition(id == 42 && price == 12.5)
}
print(try document.xmlString(options: [.prettyPrinted]))
```

Typed reads use the Swift type's literal parser. Missing and malformed values
both return nil. For example, Bool accepts `true` and `false`. To test the
presence of an HTML Boolean attribute, check its attribute subscript for nil.
