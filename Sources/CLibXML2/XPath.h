#pragma once

// XPath uses the common node header for documents, attributes and namespaces.
// Keep the type-dependent C casts at the library boundary.
static inline xmlNodePtr swiftXMLDocumentNode(xmlDocPtr doc) { return (xmlNodePtr)doc; }
static inline xmlAttrPtr swiftXMLXPathAttribute(xmlNodePtr node) {
    return node->type == XML_ATTRIBUTE_NODE ? (xmlAttrPtr)node : NULL;
}
static inline xmlNsPtr swiftXMLXPathNamespace(xmlNodePtr node) {
    return node->type == XML_NAMESPACE_DECL ? (xmlNsPtr)node : NULL;
}

static inline xmlXPathObjectPtr swiftXMLXPathPop(xmlXPathParserContextPtr parser) {
#if LIBXML_VERSION >= 21400
    return xmlXPathValuePop(parser);
#else
    return valuePop(parser);
#endif
}

// Consume the object on both success and failure. Since 2.11 libxml2 itself
// destroys the object when a stack push fails.
static inline int swiftXMLXPathPush(xmlXPathParserContextPtr parser, xmlXPathObjectPtr object) {
#if LIBXML_VERSION >= 21400
    return xmlXPathValuePush(parser, object);
#else
    int status = valuePush(parser, object);
#if LIBXML_VERSION < 21100
    if (status < 0) xmlXPathFreeObject(object);
#endif
    return status;
#endif
}
