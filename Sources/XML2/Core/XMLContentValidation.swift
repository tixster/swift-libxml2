import CLibXML2

// XML delimiters are literal byte sequences even next to combining marks.
func containsXMLDelimiter(_ text: String, _ delimiter: String) -> Bool {
    let bytes = text.utf8
    return bytes.indices.contains { bytes[$0...].starts(with: delimiter.utf8) }
}

func validateName(_ name: String) throws(XMLError) {
    guard !name.utf8.contains(0), xmlValidateNCName(name, 0) == 0 else { throw .invalidName(name) }
}

func validateContent(_ value: String) throws(XMLError) {
    guard value.utf8.count <= Int32.max else { throw .inputTooLarge }
    for scalar in value.unicodeScalars {
        switch scalar.value {
        case 9, 10, 13, 0x20...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: continue
        default: throw .invalidContent
        }
    }
}

extension XMLNamespace {
    func validate() throws(XMLError) {
        if let prefix { try validateName(prefix) }
        try validateContent(uri)
        guard !uri.isEmpty, prefix != "xmlns", uri != "http://www.w3.org/2000/xmlns/",
            (prefix == "xml") == (uri == "http://www.w3.org/XML/1998/namespace")
        else {
            throw .invalidNamespace(uri)
        }
    }

    /// A new element may shadow a binding. An existing element must keep its bindings.
    func resolve(on node: xmlNodePtr, scope: xmlNodePtr?, allowShadowing: Bool) throws(XMLError) -> xmlNsPtr {
        try validate()
        if let binding = xmlSearchNs(node.pointee.doc, scope ?? node, prefix) {
            if let href = binding.pointee.href, String(cString: href).utf8.elementsEqual(uri.utf8) { return binding }
            guard allowShadowing else { throw .invalidNamespace(uri) }
        }
        guard let binding = xmlNewNs(node, uri, prefix) else { throw .allocationFailed }
        return binding
    }
}

func validateProcessingInstruction(_ target: String, data: String) throws(XMLError) {
    try validateName(target)
    try validateContent(data)
    guard target.lowercased() != "xml", !containsXMLDelimiter(data, "?>") else { throw .invalidContent }
}
