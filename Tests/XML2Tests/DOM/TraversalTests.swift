import Testing
import XML2

@Test func namedChildren() throws {
    let doc = try XMLDocument(
        """
        <r xmlns:x="urn:b">
          <group><book>nested</book></group>
          <x:book>one</x:book><book id="42">first</book>
          <!-- gap --><book xmlns="urn:b">two</book><book>last</book>
        </r>
        """
    )
    let candidate = doc.root
    let root = try #require(candidate)
    #expect(root[child: "book"]?[attribute: "id"] == "42")
    #expect(root.children(named: "book").map(\.text) == ["first", "last"])
    #expect(root[child: "book", namespaceURI: "urn:b"]?.text == "one")
    #expect(root.children(named: "book", namespaceURI: "urn:b").map(\.text) == ["one", "two"])
    #expect(root[child: "missing"] == nil)
    #expect(root.children(named: "Book").isEmpty)
    #expect(root[child: "book\0suffix"] == nil)
}

@Test func childNamesPreserveUnicodeSpelling() throws {
    let doc = try XMLDocument("<r><é/><e\u{301}/></r>")
    let candidate = doc.root
    let root = try #require(candidate)
    #expect(root.children(named: "é").count == 1)
}

@Test func lazyTreeTraversal() throws {
    let doc = try XMLDocument("<!--before--><r>text<a><b/><c>ok</c></a><!--m--><d/></r><?end done?>")
    let candidate = doc.root
    let root = try #require(candidate)
    #expect(Array(doc.childNodeSequence) == doc.childNodes)
    #expect(root.childElements.map(\.name) == ["a", "d"])
    #expect(doc.descendantElements.map(\.name) == ["r", "a", "b", "c", "d"])
    #expect(root.descendantElements.map(\.name) == ["a", "b", "c", "d"])
    let branch = try #require(root.childElements.first)
    #expect(branch.descendantNodes.map(\.kind) == [.element, .element, .text])
    #expect(
        doc.descendantNodes.map(\.kind) == [
            .comment, .element, .text, .element, .element, .element, .text, .comment, .element, .processingInstruction,
        ]
    )
    #expect(branch.childElements.first?.childElements.isEmpty == true)
}

@Test func iteratorKeepsTreeAlive() throws {
    let elements = try XMLDocument("<r><a/><b/></r>").descendantElements
    var first = elements.makeIterator()
    var second = elements.makeIterator()
    #expect(first.next()?.name == "r")
    #expect(first.next()?.name == "a")
    #expect(second.next()?.name == "r")
    #expect(elements.map(\.name) == ["r", "a", "b"])
}

@Test func iteratorAfterEdits() throws {
    let doc = try XMLDocument("<r><a><nested/></a><b/></r>")
    let candidate = doc.root
    let root = try #require(candidate)
    let view = root.descendantElements
    var iterator = view.makeIterator()
    let next = iterator.next()
    let a = try #require(next)
    try a.node.remove()
    #expect(iterator.next() == nil)
    #expect(view.map(\.name) == ["b"])
    #expect(a.descendantElements.map(\.name) == ["nested"])
    var fresh = view.makeIterator()
    try root.appendElement("c")
    #expect(fresh.next() == nil)
    var stable = view.makeIterator()
    try root.setAttribute("id", value: "1")
    #expect(stable.next()?.name == "b")
}

@Test func traversalSkipsDeclarations() throws {
    let doc = try XMLDocument("<!DOCTYPE r [<!ENTITY hi 'hello'>]><r>&hi;<after/></r>")
    #expect(doc.descendantNodes.map(\.kind) == [.documentType, .element, .entityReference, .element])
    #expect(doc.childNodeSequence.first?.descendantNodes.isEmpty == true)
}
