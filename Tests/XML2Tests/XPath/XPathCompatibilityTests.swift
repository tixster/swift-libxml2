#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif
import XML2
import Testing

// Foundation also defines XMLDocument on Apple platforms.
private typealias Document = XML2::XMLDocument

@Test func namespacesAndXPath() throws {
    let doc = try Document("<r xmlns='urn:test'><a id='1'/><a id='2'>ok</a></r>")
    let matches = try doc.elements(matching: "//t:a[@id='2']", namespaces: ["t": "urn:test"])
    #expect(matches.map(\.text) == ["ok"])
    #expect(matches.first?.namespaceURI == "urn:test")
    #expect(try doc.elements(matching: "//a").isEmpty)
    #expect(try doc.elements(matching: "//@id").isEmpty)
    #expect(throws: XMLError.expectedNodeSet) { try doc.elements(matching: "count(//*)") }
    #expect(throws: XMLError.invalidXPath("//*[")) { try doc.elements(matching: "//*[") }
    #expect(throws: XMLError.invalidNamespace("")) { try doc.elements(matching: ".", namespaces: ["": "urn:test"]) }
}
