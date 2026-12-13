# Validate a document

Compile an ``XMLSchema`` and distinguish a validation mismatch from a processing failure.

## Validation

```swift
import XML2

let schema = try XMLSchema("""
    <xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema">
        <xs:element name="price" type="xs:positiveInteger"/>
    </xs:schema>
    """, kind: .xsd)
let document = try XMLDocument("<price>-1</price>")
let report = try document.validate(against: schema)
for diagnostic in report.diagnostics {
    print(diagnostic.line, diagnostic.message)
}
```

`XMLSchema` is noncopyable. Reuse it for sequential validations. Each call
creates a fresh validation context. A document that violates the schema returns
`XMLValidationReport` with `isValid == false`. Schema compilation errors throw
`XMLError.invalidSchema`. Internal validator errors throw `XMLError.validationFailed`.
Diagnostics contain the available libxml2 details. DTD callbacks may report zero
for a missing code or location. Schematron compilation can produce only a generic
diagnostic on older libxml2 versions.

| Kind | Input |
| --- | --- |
| `.dtd` | UTF-8 declarations such as `<!ELEMENT book EMPTY>` using internal subset syntax |
| `.xsd` | W3C XML Schema |
| `.relaxNG` | Relax NG XML syntax |
| `.schematron` | Schematron rules supported by the installed libxml2 |

For an embedded DTD use `try document.validateDTD()`. It rejects an external
document type identifier and throws `.missingDTD` when the subset is absent.

Use String, Data or Span for self-contained schemas. In-memory XSD and Relax NG
schemas with external references are rejected. For a trusted XSD or Relax NG
file with relative dependencies, use `try XMLSchema(trustedFileAt: url, kind: .xsd)`.
Only the entry URL is restricted to a file. Native libxml2 loaders resolve the
dependency graph, which may reference other paths or remote resources. Use this
initializer only when all referenced schemas are trusted.

## Validate an embedded DTD

Only internal subsets are accepted by `validateDTD()`.

```swift
import XML2

let doc = try XMLDocument("<!DOCTYPE book [<!ELEMENT book EMPTY>]><book/>")
print(try doc.validateDTD().isValid) // true
```
## Reuse a standalone DTD

```swift
import XML2

let schema = try XMLSchema("<!ELEMENT book EMPTY>", kind: .dtd)
for xml in ["<book/>", "<book>text</book>"] {
    let doc = try XMLDocument(xml)
    print(try doc.validate(against: schema).isValid) // true, then false
}
```
## Require a title with Relax NG

For schemas with dependencies, see <doc:Resources>.

```swift
import XML2

let schema = try XMLSchema("""
    <element xmlns="http://relaxng.org/ns/structure/1.0" name="book">
        <element name="title"><text/></element>
    </element>
    """, kind: .relaxNG)
let doc = try XMLDocument("<book/>")
print(try doc.validate(against: schema).isValid) // false
```
## Optional validation modules

Check ``XMLFeature/isAvailable`` on `XMLFeature.schematron` before compiling a
Schematron schema. If the library omits this module, a well-formed schema
throws `XMLError.unavailableFeature(.schematron)`. The other validators
remain usable. For scoped dependency loading, see <doc:Resources>.

## Check a business rule with Schematron

Check availability before compiling the rules.

```swift
import XML2

if XMLFeature.schematron.isAvailable {
    let schema = try XMLSchema("""
        <schema xmlns="http://purl.oclc.org/dsdl/schematron">
            <pattern id="books"><rule context="book">
                <assert test="@id">Missing book identifier</assert>
            </rule></pattern>
        </schema>
        """, kind: .schematron)
    let doc = try XMLDocument("<book/>")
    let report = try doc.validate(against: schema)
    print(report.diagnostics.map(\.message))
}
```
## See Also

- <doc:ReadingBooks>
