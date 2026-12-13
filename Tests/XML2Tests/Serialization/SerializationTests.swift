#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif
import XML2
import Testing

private typealias Document = XML2::XMLDocument

@Test(arguments: [Document.Encoding.utf8, .utf16, .isoLatin1, .ascii])
func outputEncoding(_ encoding: XML2::XMLDocument.Encoding) throws {
    let doc = try Document("<r>café 世界</r>")
    let bytes = try doc.serialized(encoding: encoding)
    let roundTrip = try Document(data: bytes)
    #expect(roundTrip.root?.text == doc.root?.text)
    var storage = ContiguousArray<UInt8>(repeating: 0, count: bytes.count)
    var output = storage.mutableSpan
    let size = try doc.serialize(into: &output, encoding: encoding)
    #expect(size == bytes.count)
    #expect(storage.elementsEqual(bytes))
}

@Test func outputOptionsAndFragments() throws {
    let doc = try Document("<r><a/><b>e &amp; f</b></r>")
    let bytes = try doc.serialized(options: [.omitDeclaration, .prettyPrinted, .expandEmptyElements])
    let xml = String(decoding: bytes, as: UTF8.self)
    #expect(!xml.contains("<?xml"))
    #expect(xml.contains("<r>\n"))
    #expect(xml.contains("<a></a>"))
    let element = doc.root?.children.last
    let child = try #require(element)
    #expect(try String(decoding: child.node.serialized(), as: UTF8.self) == "<b>e &amp; f</b>")
    #expect(try String(decoding: child.childNodes[0].serialized(), as: UTF8.self) == "e &amp; f")
}
