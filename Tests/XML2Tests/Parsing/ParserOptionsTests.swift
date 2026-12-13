#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif
import XML2
import Testing

private typealias Document = XML2::XMLDocument

@Test func parseOptions() throws {
    let source = "<r>\n  <a><![CDATA[a & b]]></a>\n</r>"
    let original = try Document(source)
    let normalized = try Document(source, options: [.removeBlankText, .mergeCDATA])
    #expect(original.root?.childNodes.count == 3)
    #expect(original.root?.children.first?.childNodes.first?.kind == .cdata)
    #expect(normalized.root?.childNodes.count == 1)
    #expect(normalized.root?.children.first?.childNodes.first?.kind == .text)
    #expect(normalized.root?.text == "a & b")
}

@Test func parserDiagnostics() throws {
    let broken = "<r>\n<child></r>"
    var errors = [XMLDiagnostic]()
    do {
        _ = try Document(broken) { errors.append($0) }
        Issue.record("Strict parsing unexpectedly succeeded")
    } catch {
        guard case let .parse(message, line, column) = error else { throw error }
        #expect(errors.last?.message == message)
        #expect(errors.last?.line == line)
        #expect(errors.last?.column == column)
    }
    let first = try #require(errors.first)
    #expect(first.code > 0)
    #expect(first.domain > 0)
    #expect(first.line == 2)
    #expect(first.severity != .warning)
    var recovered = [XMLDiagnostic]()
    let document = try Document(broken, options: [.recover]) { recovered.append($0) }
    #expect(document.root?.name == "r")
    #expect(!recovered.isEmpty)
    _ = try Document("<ok/>") { _ in Issue.record("Diagnostics leaked to another parser") }
}

@Test func htmlOptionsAndEncoding() throws {
    let doc = try Document("<p>café</p>", format: .html, options: [.noDefaultDoctype, .noImpliedElements])
    #expect(doc.root?.name == "p")
    #expect(doc.childNodes.map(\.kind) == [.element])
    let output = try doc.serialized(encoding: .utf8)
    #expect(String(decoding: output, as: UTF8.self).contains("café"))
    #expect(doc.childNodes.map(\.kind) == [.element])
}

@Test func explicitInputEncoding() throws {
    let bytes: [UInt8] = [60, 114, 62, 233, 60, 47, 114, 62]
    let doc = try Document(data: Data(bytes), encoding: .isoLatin1)
    #expect(doc.root?.text == "é")
}

@Test(arguments: ["", "<r/>\0", "<broken>"])
func diagnosticsForRejectedInput(_ source: String) {
    var diagnostics = [XMLDiagnostic]()
    do {
        _ = try Document(source) { diagnostics.append($0) }
        Issue.record("Invalid XML was accepted")
    } catch {
        #expect(!diagnostics.isEmpty)
        #expect(diagnostics.last?.severity == .fatal)
    }
}

@Test func concurrentDiagnostics() async {
    await withTaskGroup(of: Bool.self) { group in
        for line in 2...12 {
            group.addTask {
                let input = "<r>" + String(repeating: "\n", count: line - 1) + "</mismatch>"
                var messages = [XMLDiagnostic]()
                do {
                    _ = try Document(input) { messages.append($0) }
                    return false
                } catch {
                    return messages.first?.line == line
                }
            }
        }
        for await correctLine in group { #expect(correctLine) }
    }
}

@Test(arguments: [
    "<!DOCTYPE r><r/>",
    "<!DOCTYPE r [<!ENTITY x 'test'>]><r>&x;</r>",
    "<!DOCTYPE r SYSTEM 'urn:example'><r/>",
])
func rejectDoctype(_ source: String) throws {
    for options: Document.ParseOptions in [[.rejectDoctype], [.rejectDoctype, .recover]] {
        var diagnostics = [XMLDiagnostic]()
        do {
            _ = try Document(source, options: options) { diagnostics.append($0) }
            Issue.record("Accepted a forbidden DOCTYPE")
        } catch {
            #expect(diagnostics.last?.message == "DOCTYPE is disabled")
            #expect(diagnostics.last?.line == 1)
        }
    }
    let legal = try Document("<r><![CDATA[<!DOCTYPE r>]]></r>", options: [.rejectDoctype])
    #expect(legal.root?.text == "<!DOCTYPE r>")
}
