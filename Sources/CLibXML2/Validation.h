#pragma once

#include <libxml/valid.h>
#include <libxml/xmlschemas.h>
#include <libxml/xmlschemastypes.h>
#include <libxml/relaxng.h>
#include <libxml/schematron.h>
#include <stdarg.h>
#include <stdio.h>

// The legacy DTD validator only exposes variadic callbacks. Adapt each
// invocation to a synchronous structured diagnostic without global hooks.
typedef struct {
    xmlValidCtxtPtr context;
    xmlStructuredErrorFunc report;
    void *user;
} SwiftXMLValiditySink;

static inline void swiftXMLValidityReport(void *data, xmlErrorLevel level,
                                          const char *format, va_list args) {
    SwiftXMLValiditySink *sink = (SwiftXMLValiditySink *)data;
    char message[2048];
    if (vsnprintf(message, sizeof(message), format, args) < 0) return;
    xmlError error = {0};
    error.domain = XML_FROM_VALID;
    error.level = level;
    error.message = message;
    if (sink->context->node) error.line = (int)xmlGetLineNo(sink->context->node);
    sink->report(sink->user, &error);
}

static inline void swiftXMLValidityError(void *data, const char *format, ...) {
    va_list args;
    va_start(args, format);
    swiftXMLValidityReport(data, XML_ERR_ERROR, format, args);
    va_end(args);
}

static inline void swiftXMLValidityWarning(void *data, const char *format, ...) {
    va_list args;
    va_start(args, format);
    swiftXMLValidityReport(data, XML_ERR_WARNING, format, args);
    va_end(args);
}

static inline int swiftXMLValidateDTD(xmlDocPtr doc, xmlDtdPtr dtd, bool embedded,
                                       xmlStructuredErrorFunc report, void *user) {
    xmlValidCtxtPtr context = xmlNewValidCtxt();
    if (!context) return -1;
    SwiftXMLValiditySink sink = {context, report, user};
    context->userData = &sink;
    context->error = swiftXMLValidityError;
    context->warning = swiftXMLValidityWarning;
    int status = embedded ? xmlValidateRoot(context, doc) : 1;
    if (status == 1) status = xmlValidateDtd(context, doc, dtd);
    xmlFreeValidCtxt(context);
    return status < 0 ? -1 : !status;
}

typedef struct _xmlSchematron *SwiftXMLSchematron;

static inline SwiftXMLSchematron swiftXMLCompileSchematron(xmlDocPtr doc) {
#ifdef LIBXML_SCHEMATRON_ENABLED
    xmlSchematronParserCtxtPtr parser = xmlSchematronNewDocParserCtxt(doc);
    if (!parser) return NULL;
    xmlSchematronPtr schema = xmlSchematronParse(parser);
    xmlSchematronFreeParserCtxt(parser);
    return schema;
#else
    return NULL;
#endif
}

static inline void swiftXMLFreeSchematron(SwiftXMLSchematron schema) {
#ifdef LIBXML_SCHEMATRON_ENABLED
    xmlSchematronFree(schema);
#endif
}

static inline int swiftXMLValidateSchematron(SwiftXMLSchematron schema, xmlDocPtr doc,
                                             xmlStructuredErrorFunc report, void *user) {
#ifdef LIBXML_SCHEMATRON_ENABLED
    xmlSchematronValidCtxtPtr context = xmlSchematronNewValidCtxt(schema, XML_SCHEMATRON_OUT_ERROR);
    if (!context) return -1;
    xmlSchematronSetValidStructuredErrors(context, report, user);
    int status = xmlSchematronValidateDoc(context, doc);
    xmlSchematronFreeValidCtxt(context);
    return status;
#else
    return -1;
#endif
}
