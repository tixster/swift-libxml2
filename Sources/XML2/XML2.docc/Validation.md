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

## Optional validation modules

Check ``XMLFeature/isAvailable`` on `XMLFeature.schematron` before compiling a
Schematron schema. If the library omits this module, a well-formed schema
throws `XMLError.unavailableFeature(.schematron)`. The other validators
remain usable. For scoped dependency loading, see <doc:Resources>.

## See Also

- <doc:ReadingBooks>
