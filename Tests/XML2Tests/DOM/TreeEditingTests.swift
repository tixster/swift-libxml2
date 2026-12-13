import XML2
import Testing

private func root(_ source: String) throws -> XMLElement {
    let element = try XMLDocument(source).root
    return try #require(element)
}

@Test func detachAndReattach() throws {
    let parent = try root("<r><a><b>hello</b></a><c/></r>")
    let a = parent.children[0]
    let b = a.children[0]
    let c = parent.children[1]
    try a.node.remove()
    try a.node.remove()
    #expect(a.parent == nil)
    #expect(b.parent?.node == a.node)
    #expect(b.text == "hello")
    #expect(try parent.elements(matching: ".//b").isEmpty)
    let moved = try a.node.move(to: c)
    #expect(moved == a.node)
    #expect(b.parent?.parent?.node == c.node)
    try c.node.remove()
    try a.node.remove()
    #expect(parent.children.isEmpty)
    #expect(b.text == "hello")
}

@Test func namespaceSafeMove() throws {
    let doc = try XMLDocument(
        "<r><a xmlns:p='urn:a'><p:x p:id='1'><y/></p:x></a><b xmlns='urn:d' xmlns:p='urn:b'/></r>"
    )
    let element = doc.root
    let r = try #require(element)
    let x = r.children[0].children[0]
    let b = r.children[1]
    let moved = try x.node.move(to: b)
    #expect(moved == x.node)
    #expect(x.parent?.node == b.node)
    let copy = try XMLDocument(data: doc.serialized())
    let nodes = try copy.elements(matching: "//*[local-name()='x']")
    let parsed = try #require(nodes.first)
    #expect(parsed.namespaceURI == "urn:a")
    #expect(parsed[attribute: "id", namespaceURI: "urn:a"] == "1")
    #expect(parsed.children.first?.namespaceURI == nil)
}

@Test func copyAndMoveBetweenTrees() throws {
    let target = try XMLDocument(root: "target", namespace: .init(uri: "urn:t"))
    let element = target.root
    let destination = try #require(element)
    do {
        let source = try root("<r xmlns:p='urn:p'><a p:id='42'><p:b>original</p:b></a></r>")
        let a = source.children[0]
        let copied = try a.node.copy(to: destination)
        #expect(source.children.count == 1)
        try a.setAttribute("edited", value: "yes")
        let moved = try a.node.move(to: destination)
        #expect(a.parent == nil)
        #expect(source.children.isEmpty)
        #expect(copied != moved)
        #expect(copied.element?[attribute: "edited"] == nil)
        #expect(moved.element?[attribute: "edited"] == "yes")
        #expect(a.children.first?.text == "original")
    }
    let parsed = try XMLDocument(data: target.serialized())
    let nodes = try parsed.elements(matching: "//a[@p:id='42']/p:b", namespaces: ["p": "urn:p"])
    #expect(nodes.map(\.text) == ["original", "original"])
}

@Test func replaceAndRetain() throws {
    let doc = try XMLDocument("<r>start<a><child/></a>end</r>")
    let element = doc.root
    let r = try #require(element)
    let old = r.children[0]
    let source = try root("<replacement>new</replacement>")
    let new = try old.node.replace(withCopyOf: source.node)
    #expect(r.childNodes.map(\.text) == ["start", "new", "end"])
    #expect(old.parent == nil)
    #expect(old.children.first?.name == "child")
    #expect(new != source.node)
    let replacement = try r.node.replace(withCopyOf: old.node)
    #expect(doc.root?.node == replacement)
    #expect(doc.root?.name == "a")
    #expect(r.text == "startnewend")
    #expect(new.parent?.node == r.node)
}

@Test func mergingTextKeepsBothHandles() throws {
    let r = try root("<r><a>one</a><b>two</b></r>")
    let a = r.children[0]
    let b = r.children[1]
    let first = a.childNodes[0]
    let second = b.childNodes[0]
    let merged = try second.move(to: a)
    #expect(first == merged)
    #expect(first.text == "onetwo")
    #expect(second.text == "two")
    #expect(second.parent == nil)
    #expect(b.childNodes.isEmpty)
}

@Test func rejectedEditsKeepStructure() throws {
    let r = try root("<!DOCTYPE r [<!ENTITY x 'value'>]><r><a><b/>&x;</a></r>")
    let a = r.children[0]
    let b = a.children[0]
    let other = try root("<other/>")
    #expect(throws: XMLError.invalidTreeOperation) { try r.node.remove() }
    #expect(throws: XMLError.invalidTreeOperation) { try a.node.move(to: b) }
    #expect(throws: XMLError.invalidTreeOperation) { try a.node.move(to: a) }
    #expect(throws: XMLError.crossDocumentEntityReference) { try a.node.move(to: other) }
    #expect(r.text == "value")
    #expect(a.parent?.node == r.node)
    #expect(other.children.isEmpty)
}

@Test func boundedSerialization() throws {
    let doc = try XMLDocument("<r>世界</r>")
    let expected = try doc.serialized()
    var storage = ContiguousArray<UInt8>(repeating: 0xFF, count: expected.count - 1)
    do {
        var short = storage.mutableSpan
        _ = try doc.serialize(into: &short)
        Issue.record("Expected an insufficient capacity error")
    } catch {
        #expect(error == .insufficientCapacity(required: expected.count))
    }
    #expect(storage.allSatisfy { $0 == 0xFF })
    storage.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF])
    var output = storage.mutableSpan
    let size = try doc.serialize(into: &output)
    #expect(size == expected.count)
    #expect(storage.prefix(size).elementsEqual(expected))
    #expect(storage.suffix(3).allSatisfy { $0 == 0xFF })
}
