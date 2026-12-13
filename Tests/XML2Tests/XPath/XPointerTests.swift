import Testing
import XML2

@Test func xPointerNodes() throws {
    let doc = try XMLDocument("<r><a/><b xml:id='second'>hello</b></r>")
    let expected = try doc.xpath("/r/b")
    #expect(try XPathResult.nodes(doc.xPointer("element(/1/2)")) == expected)
    #expect(try XPathResult.nodes(doc.xPointer("second")) == expected)
    #expect(try XPathResult.nodes(doc.xPointer("xpointer(/r/b)")) == expected)
    #expect(throws: XMLError.invalidXPointer("xpointer(")) { try doc.xPointer("xpointer(") }
}

@Test func pointerRanges() throws {
    let doc = try XMLDocument("<r><a>hello</a><b>world</b></r>")
    let source = "xpointer(/r/a/range-to(/r/b))"
    guard XMLFeature.xPointerRanges.isAvailable else {
        #expect(throws: XMLError.unavailableFeature(.xPointerRanges)) { try doc.xPointerRanges(source) }
        return
    }
    let range = try #require(doc.xPointerRanges(source).first)
    #expect(range.start.element?.name == "a")
    #expect(range.end.element?.name == "b")
    let text = try #require(doc.xPointerRanges("xpointer(string-range(/r/a,'ell'))").first)
    #expect(text.startIndex == 2)
    #expect(text.endIndex == 4)
    #expect(text.start.text == "hello")
    #expect(throws: XMLError.invalidXPointer("element(/1)")) { try doc.xPointerRanges("element(/1)") }
}
