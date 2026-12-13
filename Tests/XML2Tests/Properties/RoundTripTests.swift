import Testing
import XML2

import struct Foundation.Data
import class Foundation.ProcessInfo

// A stable seed uniquely identifies each input, even if the run length changes.
private struct Generator {
    var state: UInt64

    mutating func below(_ limit: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(state >> 32) % limit
    }
}

private struct Sample {
    var names: [String] = []
    var text = ""

    mutating func accept(_ event: XMLEvent) {
        switch event {
        case .startElement(let name, _, _): names.append(name.localName)
        case .text(let value), .cdata(let value): text += value
        default: break
        }
    }
}

@Test func randomizedRoundTrips() throws {
    let env = ProcessInfo.processInfo.environment
    let first = try #require(UInt64(env["XML2_SEED"] ?? "1"))
    let count = try #require(Int(env["XML2_CASES"] ?? "64"))
    try #require((1...1_000_000).contains(count))
    for offset in 0..<count {
        let seed = first &+ UInt64(offset)
        do {
            try roundTrip(seed)
        } catch {
            Issue.record(error, "Reproduce with XML2_SEED=\(seed) XML2_CASES=1")
            return
        }
    }
}

private func roundTrip(_ seed: UInt64) throws {
    var random = Generator(state: seed)
    let values = ["☀️", "e\u{301}", "水", "🦊", "Привет", "a & b", "<x/>", "\"'", "a\nb"]
    let doc = try XMLDocument(root: "r")
    let candidate = doc.root
    let root = try #require(candidate)
    var parents = [root]
    var expected = Sample()
    for index in 0..<(1 + random.below(24)) {
        let parent = parents[random.below(parents.count)]
        let name = "n\(index)"
        let child = try parent.appendElement(name)
        try child.setAttribute("id", value: String(index))
        let value = values[random.below(values.count)]
        if random.below(2) == 0 { try child.appendCDATA(value) } else { try child.appendText(value) }
        if random.below(3) == 0 { try child.appendComment("ok") }
        parents.append(child)
    }
    expected.names = doc.descendantElements.map(\.name)
    expected.text = root.text
    let data = try doc.serialized()
    let parsed = try XMLDocument(data: data, options: [.rejectDoctype])
    let note = Comment(rawValue: "XML2_SEED=\(seed) XML2_CASES=1")
    try #require(parsed.root?.text == expected.text, note)
    try #require(parsed.descendantElements.map(\.name) == expected.names, note)
    try #require(try parsed.serialized() == data, note)

    let reader = try XMLReader(data: data)
    var pull = Sample()
    for result in reader.results { pull.accept(try result.get()) }
    var push = Sample()
    var parser = try XMLPushParser { push.accept($0) }
    var offset = 0
    while offset < data.count {
        let end = min(data.count, offset + 1 + random.below(43))
        try parser.feed(data.span.extracting(offset..<end))
        offset = end
    }
    try parser.finish()
    for sample in [pull, push] {
        try #require(sample.names == expected.names, note)
        try #require(sample.text == expected.text, note)
    }

    // Drop the closing root tag and require the strict parser to report a parse error.
    let truncated = data.span.extracting(0..<(data.count - 5))
    do {
        _ = try XMLDocument(bytes: truncated)
        Issue.record("Accepted incomplete XML at seed \(seed)")
    } catch {
        guard case .parse = error else { throw error }
    }
}
