import CLibXML2

/// Takes ownership only of strings that the caller must free with xmlFree.
struct OwnedXMLString: ~Copyable {
    private let pointer: UnsafeMutablePointer<xmlChar>

    init?(_ pointer: UnsafeMutablePointer<xmlChar>?) {
        guard let pointer else { return nil }
        self.pointer = pointer
    }

    deinit { swiftXMLFree(pointer) }

    var string: String {
        if #available(anyAppleOS 26.0, *) {
            // libxml2 returns NUL-terminated bytes. The borrow ends before deinit.
            let bytes = unsafe Span<UInt8>(_unsafeStart: pointer, count: Int(xmlStrlen(pointer)))
            if let utf8 = try? UTF8Span(validating: bytes) {
                return String(copying: utf8)
            }
        }
        // Also preserves replacement-character decoding for malformed UTF-8.
        return String(cString: pointer)
    }
}
