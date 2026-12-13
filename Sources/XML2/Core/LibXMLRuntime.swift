import CLibXML2

/// Let Swift serialize first use of libxml2's process-wide registries.
/// Global cleanup is unsafe while other consumers may still use the library.
enum LibXMLRuntime {
    static let initialized: Void = {
        xmlInitParser()
        swiftXMLInitLegacyEncodings()
    }()
}
