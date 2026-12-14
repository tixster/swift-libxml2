import Testing
import XML2

@Test func scopedCSSSelectors() throws {
    let page = try XMLDocument(
        html: """
            <div id="catalog"><article class="card new"><a href="/a.jpg" data-title="O'Brien">A</a></article>
            <article class="card"><div><a href="/b.png">B</a></div></article></div>
            <a href="">C</a><a>D</a>
            """
    )
    let found = try page.selectFirst("DIV#catalog")
    let catalog = try #require(found)
    #expect(try catalog.select("article.card > a[href]").texts == ["A"])
    #expect(try catalog.select(".card a").texts == ["A", "B"])
    #expect(try catalog.select("article[class~=new] a[HREF^='/'][href$='.jpg']").texts == ["A"])
    #expect(try catalog.select("a[data-title=\"O'Brien\"]").texts == ["A"])
    #expect(try catalog.select("a[data-title=\"'] | //* | ['\"]").isEmpty)
    #expect(try catalog.select("a[href*=png], article > a, .card a").texts == ["A", "B"])
    #expect(try catalog.selectFirst("a[href*=png], .new > a")?.text == "A")
    #expect(try catalog.select("a[href^='']").isEmpty)
    #expect(try catalog.select("#catalog").isEmpty)
    #expect(try catalog.select("*").count == 5)
    let anchors = try page.select("a")
    #expect(anchors.attributeValues("href") == ["/a.jpg", "/b.png", ""])
    #expect(anchors.texts == ["A", "B", "C", "D"])
    for bad in ["", " ", ".", "a,", "div > > a", "a[", "[x=]", "a:hover", "a + b", "a\0", "a[foo='bad]"] {
        #expect(throws: XMLError.invalidSelector(bad)) { try catalog.select(bad) }
    }
}

@Test func htmlMetadataAndRelativeLinks() throws {
    let page = try XMLDocument(
        html: """
            <html><head><title> One   Two </title><base href="../media/"><base href="/ignored/">
            <meta name="Description" content="text"><meta property="og:image" content="icon.jpg">
            <link rel="alternate Canonical" href="main"></head>
            <body><a href="next">Next</a><a>empty</a><img src="/logo.png"></body></html>
            """,
        baseURI: XMLURI("https://example.org/posts/1")
    )
    let title = page.title
    let metadata = page.meta("description")
    let image = page.meta(property: "og:image")
    let canonical = page.canonicalURL
    let links = page.links
    let images = page.images
    let body = page.body
    #expect(title == "One Two")
    #expect(metadata == "text")
    #expect(image == "icon.jpg")
    #expect(canonical?.string == "https://example.org/media/main")
    #expect(links.count == 1)
    #expect(try links.first?.resolvedURI(for: "href")?.string == "https://example.org/media/next")
    #expect(try images.first?.resolvedURI(for: "src")?.string == "https://example.org/logo.png")
    #expect(try body?.resolvedURI(for: "href") == nil)
    try page.head?[child: "base"]?.setAttribute("href", value: "/new/")
    #expect(try links.first?.resolvedURI(for: "href")?.string == "https://example.org/new/next")
    let noBase = try XMLDocument(html: "<a href='next'>A</a><a href='https://example.org'>B</a>")
    let unresolved = noBase.links
    #expect(try unresolved[0].resolvedURI(for: "href") == nil)
    #expect(try unresolved[1].resolvedURI(for: "href")?.host == "example.org")
}

@Test func xmlSelectorsAndURI() throws {
    let doc = try XMLDocument(
        "<r xmlns='urn:r' xml:base='img/'><A href='x'/><a/></r>",
        baseURI: XMLURI("https://example.org/dir/")
    )
    let upper = try doc.select("r > A")
    #expect(upper.count == 1)
    #expect(try upper.first?.resolvedURI(for: "href")?.string == "https://example.org/dir/img/x")
    let body = doc.body
    #expect(body == nil)
}

@Test func fragmentSyntaxAndNavigation() throws {
    let doc = try XMLDocument(html: "<p>  one  <b>  two </b><!--m--> \n <br>  </p>")
    let match = try doc.selectFirst("p")
    let p = try #require(match)
    let b = try #require(p.firstElementChild)
    let br = try #require(p.lastElementChild)
    #expect(b.nextElementSibling?.node == br.node)
    #expect(br.previousElementSibling?.node == b.node)
    #expect(b.ancestors.map(\.name) == ["p", "body", "html"])
    #expect(b.siblings.map(\.name) == ["br"])
    #expect(b.closest(named: "p")?.node == p.node)
    #expect(b.closest(named: "b")?.node == b.node)
    #expect(b.trimmedText == "two")
    #expect(p.normalizedText == "one two")
    #expect(p.hasText && !p.isEmpty)
    #expect(!br.hasText && br.isEmpty)
    #expect(try br.innerHTML() == "")
    #expect(try br.outerHTML() == "<br>")
    #expect(try br.outerXML() == "<br/>")
    #expect(try p.innerHTML().contains("</b><!--m-->"))
    #expect(try p.innerXML().contains("<br/>"))
    #expect(try p.outerHTML().hasPrefix("<p>"))
}

@Test func classAndAttributeChanges() throws {
    let element = try #require(try XMLDocument("<r xmlns:x='urn:x' id='1' x:id='2' class='a b a' empty=''/>").root)
    #expect(element.id == "1")
    #expect(element.hasAttribute("empty"))
    #expect(try element.removeAttribute("id", namespaceURI: "urn:x"))
    #expect(!element.hasAttribute("id", namespaceURI: "urn:x"))
    #expect(element.id == "1")
    #expect(try !element.removeAttribute("missing"))
    try element.addClass("a")
    try element.removeClass("a")
    #expect(element.classes == ["b"])
    #expect(try element.toggleClass("c"))
    #expect(try !element.toggleClass("b"))
    #expect(element.classes == ["c"])
    #expect(throws: XMLError.invalidContent) { try element.addClass("x y") }
    try element.removeClass("c")
    #expect(!element.hasAttribute("class"))
}

@Test func unwrapAndReplaceMixedContent() throws {
    let doc = try XMLDocument("<r>before<w xmlns:x='urn:x'>in<x:a/><!--c-->end</w>after</r>")
    let candidate = doc.root
    let r = try #require(candidate)
    let w = try #require(r.firstElementChild)
    let a = try #require(w.firstElementChild)
    let text = try #require(w.childNodes.first)
    var cursor = r.descendantElements.makeIterator()
    try w.unwrap()
    #expect(cursor.next() == nil)
    #expect(w.parent == nil && w.isEmpty)
    #expect(text.text == "in")
    #expect(a.parent?.node == r.node)
    #expect(r.text == "beforeinendafter")
    let copy = try XMLDocument(r.outerXML())
    let uri = copy.root?.firstElementChild?.namespaceURI
    #expect(uri == "urn:x")
    try r.prependElement("title", text: "<&", attributes: ["id": "t"])
    #expect(r.childNodes.first?.element?.id == "t")
    #expect(throws: XMLError.invalidContent) { try r.setText("\0") }
    #expect(r.firstElementChild?.name == "title")
    try r.setText("<literal>")
    #expect(try r.innerXML() == "&lt;literal&gt;")
    #expect(a.parent == nil && a.namespaceURI == "urn:x")
    try r.removeChildren()
    #expect(r.isEmpty)
    #expect(throws: XMLError.invalidTreeOperation) { try r.unwrap() }
    #expect(throws: XMLError.invalidTreeOperation) { try r.remove() }
}

@Test func htmlBooleanAttributesAndRawText() throws {
    let doc = try XMLDocument(html: "<html><body><input disabled><script>if (a < b && c) f()</script></body></html>")
    let match = try doc.selectFirst("input[disabled]")
    let input = try #require(match)
    #expect(input.hasAttribute("disabled"))
    #expect(try input.removeAttribute("disabled"))
    #expect(!input.hasAttribute("disabled"))
    let script = try doc.selectFirst("script")
    #expect(try script?.innerHTML() == "if (a < b && c) f()")
}

@Test func markupAcrossFormats() throws {
    let doc = try XMLDocument("<r><p>A &amp; B<br/></p></r>")
    let p = try doc.selectFirst("p")
    #expect(try p?.innerHTML() == "A &amp; B<br>")
    #expect(try p?.outerHTML() == "<p>A &amp; B<br></p>")
    #expect(try p?.innerXML() == "A &amp; B<br/>")
}

@Test func detachedEditsPreserveHandles() throws {
    let doc = try XMLDocument("<r><a/><b/><c/></r>")
    let root = doc.root
    let b = try #require(root?[child: "b"])
    try b.remove()
    #expect(root?.children.map(\.name) == ["a", "c"])
    #expect(b.parent == nil)
    let title = try b.prependElement("title")
    try title.setText("ok")
    #expect(try b.outerXML() == "<b><title>ok</title></b>")
    try title.setText("")
    #expect(title.isEmpty)
}
