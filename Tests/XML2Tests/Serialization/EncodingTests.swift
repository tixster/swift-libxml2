#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif
import XML2
import Testing

// Foundation also defines XMLDocument on Apple platforms.
private typealias Document = XML2::XMLDocument

@Test func byteEncodingAndRoundTrip() throws {
    var bytes = Data("<?xml version='1.0' encoding='ISO-8859-1'?><a>".utf8)
    bytes.append(0xE9)
    bytes.append(contentsOf: "</a>".utf8)
    let doc = try Document(data: bytes)
    #expect(doc.root?.text == "é")
    #expect(try Document(data: doc.serialized()).root?.text == "é")
}
