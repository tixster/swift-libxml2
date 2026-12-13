import Testing
import XML2

@Test @available(anyAppleOS 27.0, *)
func throwingReaderIteration() throws {
    var reader = try XMLReader("<r><item/>end</r>")
    var events: [XMLEvent] = []
    for try event in reader {
        events.append(event)
        if events.count == 2 { break }
    }
    #expect(events.count == 2)
    let next = try reader.next()
    #expect(next == .endElement(XMLName("item")))
    for try event in reader { events.append(event) }
    #expect(events.suffix(2) == [.text("end"), .endElement(XMLName("r"))])
    let eof = try reader.next()
    #expect(eof == nil)
}

@Test @available(anyAppleOS 27.0, *)
func throwingReaderFailure() throws {
    let reader = try XMLReader("<a><b></a>")
    do {
        for try _ in reader {}
        Issue.record("Expected an XML parse error")
    } catch {
        guard case .parse = error else { throw error }
    }
}

@Test func readerResults() throws {
    let reader = try XMLReader("<r/>")
    var events: [XMLEvent] = []
    for result in reader.results { events.append(try result.get()) }
    #expect(events == [.startElement(XMLName("r"), attributes: [], namespaces: []), .endElement(XMLName("r"))])
    let invalid = try XMLReader("<r>")
    var failures = 0
    for result in invalid.results {
        if case .failure(.parse) = result { failures += 1 }
    }
    #expect(failures == 1)
}

@Test func recursiveReaderInput() throws {
    var view: XMLReader.Results?
    var rejected = false
    var bytes = ("<r>" + String(repeating: "x", count: 8192) + "</r>").utf8.makeIterator()
    let reader = try XMLReader { output in
        if let result = view?.next(), case .failure(.streamIO) = result { rejected = true }
        var count = 0
        while count < output.count, let byte = bytes.next() {
            output[count] = byte
            count += 1
        }
        return count
    }
    view = reader.results
    defer { view = nil }
    var events = [XMLEvent]()
    for result in reader.results { events.append(try result.get()) }
    #expect(rejected)
    #expect(events.last == .endElement(XMLName("r")))
}

@Test func readerRetainsUTF8Source() throws {
    let payload = String(repeating: "🌊水", count: 8000)
    var source = "<r>" + payload + "</r>"
    let reader = try XMLReader(source)
    source.removeAll()
    var text = ""
    for result in reader.results {
        if case .text(let value) = try result.get() { text += value }
    }
    #expect(text == payload)
}
