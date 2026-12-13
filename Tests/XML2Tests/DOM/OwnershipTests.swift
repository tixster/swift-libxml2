#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif
import XML2
import Testing

// Foundation also defines XMLDocument on Apple platforms.
private typealias Document = XML2::XMLDocument

@Test func treeAndLifetime() throws {
    let element = try Document("<r>text<!-- skip --><a id='1'>Привет &amp; <b>мир</b></a></r>").root
    let root = try #require(element)
    #expect(root.children.map(\.name) == ["a"])
    let child = try #require(root.children.first)
    #expect(child[attribute: "id"] == "1")
    #expect(child[attribute: "missing"] == nil)
    #expect(child.text == "Привет & мир")
    #expect(try child.elements(matching: "./b").first?.text == "мир")
}

@Test func ownershipTransfer() throws {
    func rootName(_ document: borrowing Document) -> String? { document.root?.name }
    func select(_ document: consuming Document) throws -> [XML2::XMLElement] {
        try document.elements(matching: "//a")
    }

    let document = try Document("<r><a><b>ok</b></a></r>")
    let name = rootName(document)
    #expect(name == "r")
    let matches = try select(consume document)
    let match = try #require(matches.first)
    #expect(try match.elements(matching: "./b").first?.text == "ok")
}

@Test func ownedStrings() throws {
    let element = try Document("<r title='猫 &amp; 🦊' empty=''>café 🦊</r>").root
    let root = try #require(element)
    let title = root[attribute: "title"]
    let text = root.text
    #expect(root[attribute: "empty"] == "")
    #expect(root[attribute: "missing"] == nil)
    #expect(title == "猫 & 🦊")
    #expect(text == "café 🦊")
}
