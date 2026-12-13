import CLibXML2

/// Values accepted by XPath variables and scalar extension functions.
public enum XPathScalar: Equatable, Sendable {
    /// An owned XPath string value.
    case string(String)
    /// An XPath double-precision numeric value.
    case number(Double)
    /// An XPath truth value.
    case boolean(Bool)

    fileprivate func makeObject() -> xmlXPathObjectPtr? {
        switch self {
        case .string(let value): value.utf8.contains(0) ? nil : xmlXPathNewString(value)
        case .number(let value): xmlXPathNewFloat(value)
        case .boolean(let value): xmlXPathNewBoolean(value ? 1 : 0)
        }
    }

    fileprivate init?(_ value: xmlXPathObjectPtr) {
        switch value.pointee.type {
        case XPATH_STRING: self = .string(value.pointee.stringval.map { String(cString: $0) } ?? "")
        case XPATH_NUMBER: self = .number(value.pointee.floatval)
        case XPATH_BOOLEAN: self = .boolean(value.pointee.boolval != 0)
        default: return nil
        }
    }
}

private func validName(_ name: String, uri: String?) -> Bool {
    if let uri, uri.isEmpty || uri.utf8.contains(0) { return false }
    return !name.isEmpty && !name.utf8.contains(0) && xmlValidateNCName(name, 0) == 0
}

extension XPathContext {
    /// Bind a local name without the dollar sign. Rebinding replaces the previous value.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - value: The scalar value to bind.
    ///   - namespaceURI: The URI qualifying this name, if any.
    public mutating func setVariable(
        _ name: String,
        to value: XPathScalar,
        namespaceURI: String? = nil
    ) throws(XMLError) {
        guard validName(name, uri: namespaceURI), let object = value.makeObject() else {
            throw .invalidXPathVariable(name)
        }
        try bind(name, object, namespaceURI)
    }

    /// The nodes must belong to this context's document.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - nodes: Nodes belonging to the context document.
    ///   - namespaceURI: The URI qualifying this name, if any.
    public mutating func setVariable(
        _ name: String,
        nodes: [XMLNode],
        namespaceURI: String? = nil
    ) throws(XMLError) {
        guard validName(name, uri: namespaceURI), nodes.allSatisfy({ $0.tree === tree }) else {
            throw .invalidXPathVariable(name)
        }
        guard let object = xmlXPathNewNodeSet(nil) else { throw .allocationFailed }
        for node in nodes {
            guard xmlXPathNodeSetAdd(object.pointee.nodesetval, node.pointer) == 0 else {
                xmlXPathFreeObject(object)
                throw .allocationFailed
            }
        }
        try bind(name, object, namespaceURI)
    }

    private func bind(_ name: String, _ object: xmlXPathObjectPtr, _ uri: String?) throws(XMLError) {
        // Successful registration transfers ownership to the context.
        guard xmlXPathRegisterVariableNS(pointer, name, uri, object) == 0 else {
            xmlXPathFreeObject(object)
            throw .invalidXPathVariable(name)
        }
    }

    /// Removes a variable binding from this context.
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - namespaceURI: The URI qualifying this name, if any.
    public mutating func removeVariable(_ name: String, namespaceURI: String? = nil) throws(XMLError) {
        guard validName(name, uri: namespaceURI),
            xmlXPathRegisterVariableNS(pointer, name, namespaceURI, nil) == 0
        else {
            throw .invalidXPathVariable(name)
        }
    }

    /// Converts borrowed XPath arguments to an owned scalar result.
    public typealias Function = @Sendable (Span<XPathScalar>) throws -> XPathScalar

    /// Register a namespaced function. Convert node-set arguments with XPath string(), number() or boolean().
    ///
    /// - Parameters:
    ///   - name: The local name without a namespace prefix.
    ///   - namespaceURI: The URI qualifying this name, if any.
    ///   - function: The scalar callback invoked with arguments in XPath order.
    public mutating func registerFunction(
        _ name: String,
        namespaceURI: String,
        _ function: @escaping Function
    ) throws(XMLError) {
        guard validName(name, uri: namespaceURI) else { throw .invalidXPathFunction(name) }
        let key = XPathFunctions.Key(name: name, uri: namespaceURI)
        if functions.handlers[key] == nil {
            guard xmlXPathRegisterFuncNS(pointer, name, namespaceURI, invokeFunction) == 0 else {
                throw .invalidXPathFunction(name)
            }
        }
        functions.handlers[key] = function
        pointer.pointee.userData = Unmanaged.passUnretained(functions).toOpaque()
    }
}

final class XPathFunctions {
    struct Key: Hashable {
        let name: String
        let uri: String
    }

    var handlers: [Key: XPathContext.Function] = [:]
    var failure: String?
    // libxml2 2.9 caches function namespace pointers owned by the evaluating context.
    // Keep a single private compiled expression here so those pointers never escape.
    var localExpression: XPathExpression?
}

private func invokeFunction(_ parser: xmlXPathParserContextPtr?, _ count: Int32) {
    guard let parser, let context = parser.pointee.context,
        let data = context.pointee.userData, let localName = context.pointee.function,
        let uri = context.pointee.functionURI
    else { return }
    let functions = Unmanaged<XPathFunctions>.fromOpaque(data).takeUnretainedValue()
    let key = XPathFunctions.Key(name: String(cString: localName), uri: String(cString: uri))
    func fail() {
        functions.failure = key.name
        xmlXPathErr(parser, Int32(XPATH_INVALID_TYPE.rawValue))
    }
    guard let handler = functions.handlers[key] else { return fail() }
    var arguments = ContiguousArray<XPathScalar>()
    arguments.reserveCapacity(Int(count))
    for _ in 0..<count {
        guard let object = swiftXMLXPathPop(parser) else { return fail() }
        defer { xmlXPathFreeObject(object) }
        guard let scalar = XPathScalar(object) else { return fail() }
        arguments.append(scalar)
    }
    arguments.reverse()
    guard let result = try? handler(arguments.span).makeObject() else { return fail() }
    if swiftXMLXPathPush(parser, result) < 0 {
        fail()
    }
}
