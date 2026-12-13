import XML2
import Testing

@Test func mixedContent() throws {
    let nodes = try XMLDocument("<?top data?><r>one<a/>two<![CDATA[<3>]]><!--note--><?go now?></r><!--end-->").childNodes
    #expect(nodes.map(\.kind) == [.processingInstruction, .element, .comment])
    let root = try #require(nodes[1].element)
    #expect(root.parent == nil)
    #expect(root.node.previousSibling == nodes.first)
    #expect(root.node.nextSibling == nodes.last)
    let children = root.childNodes
    #expect(children.map(\.kind) == [.text, .element, .text, .cdata, .comment, .processingInstruction])
    #expect(children.map(\.text) == ["one", "", "two", "<3>", "note", "now"])
    #expect(children.map(\.name) == [nil, "a", nil, nil, nil, "go"])
    #expect(children.first?.previousSibling == nil)
    #expect(children.last?.nextSibling == nil)
    #expect(children.allSatisfy { $0.parent?.node == root.node })
    #expect(root.children.map(\.node) == [children[1]])
    #expect(root.text == "onetwo<3>")
}

@Test func expandedAttributeNames() throws {
    let element = try XMLDocument("""
        <r xmlns="urn:default" xmlns:p="urn:p"><p:a id="1" p:id="2 &amp; 3" empty=""/></r>
        """).root
    let root = try #require(element)
    #expect(root.namespaceDeclarations.map(\.prefix) == [nil, "p"])
    #expect(root.namespaceDeclarations.map(\.uri) == ["urn:default", "urn:p"])
    #expect(root.attributes.isEmpty)
    let child = try #require(root.children.first)
    #expect(child.namespaceDeclarations.isEmpty)
    #expect(child.prefix == "p")
    #expect(child[attribute: "id"] == "1")
    #expect(child[attribute: "id", namespaceURI: "urn:p"] == "2 & 3")
    #expect(child[attribute: "id", namespaceURI: "urn:default"] == nil)
    #expect(child[attribute: "id", namespaceURI: "urn:p\0extra"] == nil)
    let attributes = child.attributes
    #expect(attributes.map(\.name) == ["id", "id", "empty"])
    #expect(attributes.map(\.namespaceURI) == [nil, "urn:p", nil])
    #expect(attributes.map(\.prefix) == [nil, "p", nil])
    #expect(attributes.map(\.value) == ["1", "2 & 3", ""])
}

@Test func declarationsAreNotChildren() throws {
    let nodes = try XMLDocument("<!DOCTYPE r [<!ENTITY x 'value'>]><r>&x;</r>").childNodes
    #expect(nodes.map(\.kind) == [.documentType, .element])
    #expect(nodes.first?.childNodes.isEmpty == true)
    let reference = try #require(nodes.last?.childNodes.first)
    #expect(reference.kind == .entityReference)
    #expect(reference.name == "x")
    #expect(reference.text == "value")
    #expect(reference.childNodes.isEmpty)
}
