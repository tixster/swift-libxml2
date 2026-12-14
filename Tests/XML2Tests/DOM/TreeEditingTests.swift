import XML2
import Testing

private func root(_ source: String) throws -> XMLElement {
    let element = try XMLDocument(source).root
    return try #require(element)
}

@Test func detachAndReattach() throws {
    let parent = try root("<r><a><b>hello</b></a><c/></r>")
    let a = parent.children[0]
    let b = a.children[0]
    let c = parent.children[1]
    try a.node.remove()
    try a.node.remove()
    #expect(a.parent == nil)
    #expect(b.parent?.node == a.node)
    #expect(b.text == "hello")
    #expect(try parent.elements(matching: ".//b").isEmpty)
    let moved = try a.node.move(to: c)
    #expect(moved == a.node)
    #expect(b.parent?.parent?.node == c.node)
    try c.node.remove()
    try a.node.remove()
    #expect(parent.children.isEmpty)
    #expect(b.text == "hello")
}

@Test func namespaceSafeMove() throws {
    let doc = try XMLDocument(
        "<r><a xmlns:p='urn:a'><p:x p:id='1'><y/></p:x></a><b xmlns='urn:d' xmlns:p='urn:b'/></r>"
    )
    let element = doc.root
    let r = try #require(element)
    let x = r.children[0].children[0]
    let b = r.children[1]
    let moved = try x.node.move(to: b)
    #expect(moved == x.node)
    #expect(x.parent?.node == b.node)
    let copy = try XMLDocument(data: doc.serialized())
    let nodes = try copy.elements(matching: "//*[local-name()='x']")
    let parsed = try #require(nodes.first)
    #expect(parsed.namespaceURI == "urn:a")
    #expect(parsed[attribute: "id", namespaceURI: "urn:a"] == "1")
    #expect(parsed.children.first?.namespaceURI == nil)
}

@Test func copyAndMoveBetweenTrees() throws {
    let target = try XMLDocument(root: "target", namespace: .init(uri: "urn:t"))
    let element = target.root
    let destination = try #require(element)
    do {
        let source = try root("<r xmlns:p='urn:p'><a p:id='42'><p:b>original</p:b></a></r>")
        let a = source.children[0]
        let copied = try a.node.copy(to: destination)
        #expect(source.children.count == 1)
        try a.setAttribute("edited", value: "yes")
        let moved = try a.node.move(to: destination)
        #expect(a.parent == nil)
        #expect(source.children.isEmpty)
        #expect(copied != moved)
        #expect(copied.element?[attribute: "edited"] == nil)
        #expect(moved.element?[attribute: "edited"] == "yes")
        #expect(a.children.first?.text == "original")
    }
    let parsed = try XMLDocument(data: target.serialized())
    let nodes = try parsed.elements(matching: "//a[@p:id='42']/p:b", namespaces: ["p": "urn:p"])
    #expect(nodes.map(\.text) == ["original", "original"])
}

@Test func replaceAndRetain() throws {
    let doc = try XMLDocument("<r>start<a><child/></a>end</r>")
    let element = doc.root
    let r = try #require(element)
    let old = r.children[0]
    let source = try root("<replacement>new</replacement>")
    let new = try old.node.replace(withCopyOf: source.node)
    #expect(r.childNodes.map(\.text) == ["start", "new", "end"])
    #expect(old.parent == nil)
    #expect(old.children.first?.name == "child")
    #expect(new != source.node)
    let replacement = try r.node.replace(withCopyOf: old.node)
    #expect(doc.root?.node == replacement)
    #expect(doc.root?.name == "a")
    #expect(r.text == "startnewend")
    #expect(new.parent?.node == r.node)
}

@Test func mergingTextKeepsBothHandles() throws {
    let r = try root("<r><a>one</a><b>two</b></r>")
    let a = r.children[0]
    let b = r.children[1]
    let first = a.childNodes[0]
    let second = b.childNodes[0]
    let merged = try second.move(to: a)
    #expect(first == merged)
    #expect(first.text == "onetwo")
    #expect(second.text == "two")
    #expect(second.parent == nil)
    #expect(b.childNodes.isEmpty)
}

@Test func rejectedEditsKeepStructure() throws {
    let r = try root("<!DOCTYPE r [<!ENTITY x 'value'>]><r><a><b/>&x;</a></r>")
    let a = r.children[0]
    let b = a.children[0]
    let other = try root("<other/>")
    #expect(throws: XMLError.invalidTreeOperation) { try r.node.remove() }
    #expect(throws: XMLError.invalidTreeOperation) { try a.node.move(to: b) }
    #expect(throws: XMLError.invalidTreeOperation) { try a.node.move(to: a) }
    #expect(throws: XMLError.crossDocumentEntityReference) { try a.node.move(to: other) }
    #expect(r.text == "value")
    #expect(a.parent?.node == r.node)
    #expect(other.children.isEmpty)
}

@Test func boundedSerialization() throws {
    let doc = try XMLDocument("<r>世界</r>")
    let expected = try doc.serialized()
    var storage = ContiguousArray<UInt8>(repeating: 0xFF, count: expected.count - 1)
    do {
        var short = storage.mutableSpan
        _ = try doc.serialize(into: &short)
        Issue.record("Expected an insufficient capacity error")
    } catch {
        #expect(error == .insufficientCapacity(required: expected.count))
    }
    #expect(storage.allSatisfy { $0 == 0xFF })
    storage.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF])
    var output = storage.mutableSpan
    let size = try doc.serialize(into: &output)
    #expect(size == expected.count)
    #expect(storage.prefix(size).elementsEqual(expected))
    #expect(storage.suffix(3).allSatisfy { $0 == 0xFF })
}

@Test func detachedClonesAndStandaloneDocument() throws {
    let item = try root("<r xmlns:p='urn:p'><p:item p:id='7'><p:x>ok</p:x></p:item></r>").children[0]
    let shallow = try item.clone(deep: false)
    #expect(shallow.parent == nil)
    #expect(shallow.children.isEmpty)
    #expect(shallow.namespaceURI == "urn:p")
    #expect(shallow[attribute: "id", namespaceURI: "urn:p"] == "7")
    let deep = try item.clone()
    try deep.rename(to: "book")
    #expect(deep.text == "ok")
    #expect(deep.prefix == "p")
    #expect(item.name == "item")
    #expect(throws: XMLError.invalidName("a:b")) { try deep.rename(to: "a:b") }
    let document = try deep.asDocument()
    try deep.removeChildren()
    let parsed = try root(document.serializedString())
    #expect(parsed.name == "book")
    #expect(parsed.children.first?.namespaceURI == "urn:p")
    #expect(parsed.text == "ok")
}

@Test func insertSiblingCopiesAndAttributes() throws {
    let parent = try root("<r>\n<a id='old' keep='1'/></r>")
    let anchor = parent.children[0]
    #expect(anchor.node.path == "/r/a")
    #expect(anchor.node.lineNumber == 2)
    let source = try root("<x xmlns:p='urn:p' id='new' p:key='v'/>")
    try source.copyAttributes(to: anchor)
    #expect(anchor[attribute: "id"] == "new")
    #expect(anchor[attribute: "keep"] == "1")
    #expect(anchor[attribute: "key", namespaceURI: "urn:p"] == "v")
    let first = try anchor.insertBefore(source)
    try first.rename(to: "first")
    try anchor.insertAfter(source)
    #expect(parent.children.map(\.name) == ["first", "a", "x"])
    #expect(source.name == "x")
    #expect(throws: XMLError.invalidTreeOperation) { try parent.insertBefore(source) }
    let text = try root("<r>hello</r>").childNodes[0].clone()
    try anchor.node.insertBefore(text)
    try anchor.node.insertBefore(text)
    #expect(parent.text == "\nhellohello")
    #expect(text.parent == nil)
}

@Test func inheritedXMLPropertiesAndBindings() throws {
    let r = try root("""
        <r xmlns="urn:d" xmlns:p="urn:old" xmlns:q="urn:q" xml:lang="ru" xml:space="preserve">
          <x xmlns="" xmlns:p="urn:new"> <y xml:space="default" xml:lang=""/>text</x>
        </r>
        """)
    let x = r.children[0]
    #expect(x.language == "ru")
    #expect(x.preservesWhitespace == true)
    #expect(x.children[0].language == "")
    #expect(x.children[0].preservesWhitespace == false)
    #expect(x.childElementCount == 1)
    #expect(x.childNodes[0].isBlank)
    #expect(!x.childNodes[2].isBlank)
    #expect(r.namespace(forPrefix: nil)?.uri == "urn:d")
    #expect(x.namespace(forPrefix: nil) == nil)
    #expect(x.namespace(forURI: "urn:old") == nil)
    #expect(x.namespace(forPrefix: "p")?.uri == "urn:new")
    #expect(x.namespace(forURI: "urn:q")?.prefix == "q")
    #expect(x.inScopeNamespaces.count == 2)
}

@Test func copyMixedContentAndSingleAttribute() throws {
    let source = try root("<r xmlns:p='urn:p' id='1' p:id='2'>a<p:b/><!--c-->d</r>")
    let target = try root("<target/>")
    #expect(target.preservesWhitespace == nil)
    #expect(try source.copyAttribute("id", namespaceURI: "urn:p", to: target))
    #expect(try !source.copyAttribute("missing", to: target))
    #expect(target[attribute: "id"] == nil)
    #expect(target[attribute: "id", namespaceURI: "urn:p"] == "2")
    try source.appendProcessingInstruction("style", data: "ok")
    #expect(throws: XMLError.invalidContent) { try source.appendProcessingInstruction("XmL") }
    #expect(throws: XMLError.invalidContent) { try source.appendProcessingInstruction("x", data: "?>") }
    try source.copyChildren(to: target)
    try source.removeChildren()
    #expect(target.children.first?.namespaceURI == "urn:p")
    #expect(target.childNodes.map(\.kind) == [.text, .element, .comment, .text, .processingInstruction])
    #expect(try target.innerXML().hasSuffix("<?style ok?>"))
    try target.copyChildren(to: target)
    #expect(target.text == "adad")
}

@Test func reusableDocumentFragment() throws {
    let destination = try root("<r xmlns='urn:r'/>")
    let retained: XMLElement
    do {
        let fragment = try XMLDocumentFragment()
        try fragment.appendText("a")
        retained = try fragment.appendElement("item")
        try fragment.append(try root("<s><!--end--></s>").childNodes[0])
        try destination.appendChildren(fragment)
        try retained.setText("b")
        try destination.appendChildren(fragment.childNodes)
        #expect(fragment.childNodes.count == 3)
    }
    #expect(retained.text == "b")
    #expect(destination.text == "aab")
    #expect(destination.childNodes.count == 6)
    let parsed = try root(destination.outerXML())
    #expect(parsed.children[0].namespaceURI == nil)
    #expect(parsed.children[1].text == "b")
}

@Test func replaceDocumentRootAndKeepHandles() throws {
    let document = try XMLDocument("<!--before--><old><x/></old><!--after-->")
    let initial = document.root
    let old = try #require(initial)
    let source = try root("<a xmlns:p='urn:p'><p:new/></a>").children[0]
    let installed = try document.setRoot(source)
    try source.rename(to: "changed")
    #expect(document.root?.node == installed.node)
    #expect(installed.name == "new")
    #expect(installed.namespaceURI == "urn:p")
    #expect(document.childNodes.map(\.kind) == [.comment, .element, .comment])
    #expect(old.children.first?.name == "x")
    #expect(old.node.nextSibling == nil)
}

@Test func namespaceChangesPreserveDescendants() throws {
    let r = try root("<r xmlns='urn:old'><item><child/></item></r>")
    let item = r.children[0]
    try item.setNamespace(nil)
    try item.setNamespace(.init(prefix: "p", uri: "urn:new"))
    #expect(throws: XMLError.invalidNamespace("urn:other")) {
        try item.setNamespace(.init(prefix: "p", uri: "urn:other"))
    }
    let parsed = try root(r.outerXML()).children[0]
    #expect(parsed.prefix == "p")
    #expect(parsed.children[0].namespaceURI == "urn:old")
    let plain = try root("<r><a><b/></a></r>")
    try plain.setNamespace(.init(uri: "urn:new"))
    let result = try root(plain.outerXML())
    #expect(result.namespaceURI == "urn:new")
    #expect(result.children[0].namespaceURI == nil)
}

@Test func mergeAdjacentTextRetainsSecondHandle() throws {
    let r = try root("<r>a<separator/>b</r>")
    let first = r.childNodes[0]
    let second = r.childNodes[2]
    #expect(throws: XMLError.invalidTreeOperation) { try first.mergeText(with: second) }
    try r.children[0].remove()
    let merged = try first.mergeText(with: second)
    #expect(merged == first)
    #expect(first.text == "ab")
    #expect(second.text == "b")
    #expect(second.parent == nil)
    #expect(r.childNodes.count == 1)
}

@Test func exactNamespaceBytes() throws {
    let original = XMLNamespace(prefix: "p", uri: "urn:é")
    let conflict = XMLNamespace(prefix: "p", uri: "urn:e\u{301}")
    let doc = try XMLDocument(root: "r", namespace: original)
    let r = doc.root!
    #expect(throws: XMLError.invalidNamespace(conflict.uri)) { try r.setNamespace(conflict) }
    #expect(throws: XMLError.invalidNamespace(conflict.uri)) {
        try r.setAttribute("key", value: "1", namespace: conflict)
    }
    var writer = try XMLWriter()
    try writer.startElement("r", namespace: original)
    #expect(throws: XMLError.invalidStreamState) {
        try writer.write(.endElement(XMLName("r", prefix: "p", namespaceURI: conflict.uri)))
    }
    #expect(throws: XMLError.invalidNamespace(conflict.uri)) {
        try writer.writeAttribute("key", value: "1", namespace: conflict)
    }
}

@Test func removeLocalDefaultAndKeepExistingBindings() throws {
    let r = try root("<r xmlns:p='urn:p' xmlns='urn:r'><a><b/></a><c/></r>")
    let detached = r.children[1]
    try detached.remove()
    try r.setNamespace(nil)
    #expect(r.namespaceURI == nil)
    #expect(r.namespace(forPrefix: nil) == nil)
    #expect(r.namespace(forPrefix: "p")?.uri == "urn:p")
    #expect(detached.namespaceURI == "urn:r")
    #expect(r.children[0].namespaceURI == "urn:r")
    let parsed = try root(r.outerXML())
    #expect(parsed.namespaceURI == nil)
    #expect(parsed.children[0].children[0].namespaceURI == "urn:r")
    try r.setNamespace(.init(uri: "urn:next"))
    #expect(r.namespaceURI == "urn:next")
    #expect(r.children[0].namespaceURI == "urn:r")
}

@Test func rejectTextCopyThatWouldChangeSource() throws {
    let r = try root("<r>a<x/>b</r>")
    let left = r.childNodes[0]
    let right = r.childNodes[2]
    let x = r.childNodes[1]
    #expect(throws: XMLError.invalidTreeOperation) { try left.insertAfter(left) }
    #expect(throws: XMLError.invalidTreeOperation) { try right.insertBefore(right) }
    #expect(throws: XMLError.invalidTreeOperation) { try x.insertBefore(left) }
    #expect(throws: XMLError.invalidTreeOperation) { try x.insertAfter(right) }
    #expect(r.text == "ab")
    let other = try root("<s/>")
    try r.setAttribute("id", value: "42")
    #expect(try r.copyAttribute("id", to: other))
    #expect(other[attribute: "id"] == "42")
}
