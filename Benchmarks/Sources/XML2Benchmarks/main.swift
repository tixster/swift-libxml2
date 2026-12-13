import Dispatch
import HeapMetrics
import XML2

private func benchmark(
    _ label: String,
    bytes: Int,
    iterations: Int,
    _ run: () throws -> Int
) rethrows {
    let expected = try run()
    var samples = [UInt64]()
    for _ in 0..<iterations {
        let start = DispatchTime.now().uptimeNanoseconds
        let actual = try run()
        samples.append(DispatchTime.now().uptimeNanoseconds - start)
        precondition(actual == expected)
    }
    let median = samples.sorted()[iterations / 2]
    let speed = Double(bytes) * 1e9 / Double(max(1, median)) / 1_048_576
    print("\(label)\t\(median) ns\t\(Int(speed.rounded())) MiB/s\tresult=\(expected)")
}

private func run(rows: Int, iterations: Int) throws {
    let item = #"<item id="42"><title>Swift &amp; XML 🦊</title><price>29</price></item>"#
    let xml = "<items>" + String(repeating: item, count: rows) + "</items>"
    let bytes = xml.utf8.count
    print("input=\(bytes) bytes rows=\(rows) iterations=\(iterations)")
    _ = try XMLDocument("<warmup/>")
    let before = liveHeapBytes()
    let doc = try XMLDocument(xml)
    let after = liveHeapBytes()
    if before >= 0 && after >= 0 { print("DOM live heap delta=\(after - before) bytes") }
    try benchmark("parse", bytes: bytes, iterations: iterations) {
        let parsed = try XMLDocument(xml)
        return parsed.root?.name.utf8.count ?? 0
    }
    benchmark("traverse", bytes: bytes, iterations: iterations) {
        doc.descendantElements.reduce(0) { count, _ in count + 1 }
    }
    try benchmark("XPath", bytes: bytes, iterations: iterations) {
        try doc.elements(matching: "/items/item/title").count
    }
    try benchmark("serialize", bytes: bytes, iterations: iterations) {
        try doc.withSerializedBytes { $0.count }
    }
    try benchmark("reader", bytes: bytes, iterations: iterations) {
        var reader = try XMLReader(xml)
        var count = 0
        while let event = try reader.next() {
            if case .startElement = event { count += 1 }
        }
        precondition(count == rows * 3 + 1)
        return count
    }
}

let args = CommandLine.arguments.dropFirst()
let rows = args.first.flatMap(Int.init) ?? 10_000
let iterations = args.dropFirst().first.flatMap(Int.init) ?? 7
precondition(
    rows > 0 && iterations > 0 && iterations.isMultiple(of: 2) == false,
    "Use positive rows and an odd sample count"
)
try run(rows: rows, iterations: iterations)
