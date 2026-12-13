import CLibXML2

extension XMLDocument {
    /// Checks this document against a compiled schema. Mismatches return an invalid report.
    ///
    /// - Parameters:
    ///   - schema: The compiled validation rules to borrow.
    public func validate(against schema: borrowing XMLSchema) throws(XMLError) -> XMLValidationReport {
        guard format == .xml else { throw .invalidTreeOperation }
        let log = ValidationDiagnostics()
        defer { withExtendedLifetime(tree) {} }
        switch schema.compiled {
        case let .dtd(dtd):
            return try validateDTD(using: dtd, log: log)
        case let .xsd(compiled):
            guard let context = xmlSchemaNewValidCtxt(compiled) else { throw .allocationFailed }
            defer { xmlSchemaFreeValidCtxt(context) }
            xmlSchemaSetValidStructuredErrors(context, ValidationDiagnostics.record, log.userData)
            return try log.report(xmlSchemaValidateDoc(context, tree.pointer))
        case let .relaxNG(compiled):
            guard let context = xmlRelaxNGNewValidCtxt(compiled) else { throw .allocationFailed }
            defer { xmlRelaxNGFreeValidCtxt(context) }
            xmlRelaxNGSetValidStructuredErrors(context, ValidationDiagnostics.record, log.userData)
            return try log.report(xmlRelaxNGValidateDoc(context, tree.pointer))
        case let .schematron(compiled):
            return try log.report(
                swiftXMLValidateSchematron(compiled, tree.pointer, ValidationDiagnostics.record, log.userData)
            )
        }
    }

    /// Validate using only this XML document's internal DTD.
    public func validateDTD() throws(XMLError) -> XMLValidationReport {
        guard format == .xml else { throw .invalidTreeOperation }
        guard let subset = xmlGetIntSubset(tree.pointer) else { throw .missingDTD }
        guard subset.pointee.SystemID == nil, subset.pointee.ExternalID == nil else { throw .externalResourceDenied }
        return try validateDTD(using: subset, embedded: true, log: ValidationDiagnostics())
    }

    private func validateDTD(
        using dtd: xmlDtdPtr,
        embedded: Bool = false,
        log: ValidationDiagnostics
    ) throws(XMLError) -> XMLValidationReport {
        // DTD validation rebuilds the document's ID tables. Keep live XPath handles intact.
        guard let copy = xmlCopyDoc(tree.pointer, 1) else { throw .allocationFailed }
        defer { xmlFreeDoc(copy) }
        return try log.report(swiftXMLValidateDTD(copy, dtd, embedded, ValidationDiagnostics.record, log.userData))
    }
}
