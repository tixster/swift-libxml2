#pragma once

// SAX2 supplies the parser context as user data on older libxml2 releases.
static inline void *swiftXMLDiagnosticSink(void *data) {
#if LIBXML_VERSION >= 21300
    return data;
#else
    return data ? ((xmlParserCtxtPtr)data)->_private : NULL;
#endif
}

// The internalSubset SAX callback runs at the opening DOCTYPE declaration.
static inline void *swiftXMLStopAtDoctype(void *data) {
    xmlParserCtxtPtr context = (xmlParserCtxtPtr)data;
    xmlStopParser(context);
    return context->_private;
}

// Both readers consume the input synchronously and take a signed byte count.
static inline xmlDocPtr swiftXMLRead(
    xmlParserCtxtPtr context,
    const uint8_t * __counted_by(size) bytes __attribute__((noescape)),
    int size, bool html, const char *encoding, int flags, void *sink,
    internalSubsetSAXFunc rejectDoctype, xmlStructuredErrorFunc handler
) {
    context->_private = sink;
    if (!html && rejectDoctype)
        context->sax->internalSubset = rejectDoctype;
#if LIBXML_VERSION >= 21300
    xmlCtxtSetErrorHandler(context, handler, sink);
    if (!html) flags |= XML_PARSE_NO_XXE;
#else
    // Older HTML parsers use variadic SAX error callbacks.
    if (html) flags |= HTML_PARSE_NOERROR | HTML_PARSE_NOWARNING;
    else context->sax->serror = handler;
#endif
    if (html)
        return htmlCtxtReadMemory(context, (const char *)bytes, size, NULL, encoding, flags);
    return xmlCtxtReadMemory(context, (const char *)bytes, size, NULL, encoding, flags);
}
