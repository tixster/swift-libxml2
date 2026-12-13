import CLibXML2

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

final class ResourceDirectory {
    let descriptor: SwiftXMLFile
    let prefix: [UInt8]

    init(_ url: URL) throws(XMLError) {
        try url.requireLocalXMLFile()
        let path = url.standardized.xmlFilePath
        let fd = swiftXMLOpenRoot(path)
        guard fd >= 0 else { throw .externalResourceDenied }
        descriptor = fd
        prefix = Array((path.hasSuffix("/") ? path : path + "/").utf8)
    }

    deinit { swiftXMLCloseFile(descriptor) }

    func read(_ uri: XMLURI) throws(XMLError) -> Data {
        guard uri.scheme == "file", uri.query == nil, uri.fragment == nil,
            let url = URL(string: uri.string), url.user == nil, url.password == nil, url.port == nil
        else { throw .externalResourceDenied }
        try url.requireLocalXMLFile()
        let path = url.xmlFilePath.utf8
        guard path.starts(with: prefix) else { throw .externalResourceDenied }
        let components = path.dropFirst(prefix.count).split(separator: 47, omittingEmptySubsequences: false)
        var fd = descriptor
        defer { if fd != descriptor { swiftXMLCloseFile(fd) } }
        for (index, bytes) in components.enumerated() {
            let name = String(decoding: bytes, as: UTF8.self)
            guard !name.isEmpty, name != ".", name != ".." else { throw .externalResourceDenied }
            let child = swiftXMLOpenChild(fd, name, index + 1 < components.count)
            guard child >= 0 else { throw .externalResourceDenied }
            if fd != descriptor { swiftXMLCloseFile(fd) }
            fd = child
        }
        var result = Data()
        var buffer = ContiguousArray<UInt8>(repeating: 0, count: 16384)
        while true {
            var span = buffer.mutableSpan
            let count = swiftXMLReadFileChunk(fd, &span)
            guard count >= 0 else { throw .streamIO("Resource read failed") }
            if count == 0 { return result }
            guard result.count <= Int(Int32.max) - Int(count) else { throw .inputTooLarge }
            result.append(contentsOf: buffer.prefix(Int(count)))
        }
    }
}
