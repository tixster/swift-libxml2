#pragma once

#include <libxml/c14n.h>
#include <libxml/catalog.h>
#include <libxml/xinclude.h>
#include <libxml/xpointer.h>
#include <libxml/pattern.h>
#include <libxml/xmlregexp.h>

// Keep optional module references out of builds configured without them.
static inline int swiftXMLHasFeature(xmlFeature feature) {
    switch (feature) {
#ifdef LIBXML_C14N_ENABLED
        case XML_WITH_C14N: break;
#endif
#ifdef LIBXML_XPTR_ENABLED
        case XML_WITH_XPTR: break;
#endif
#ifdef LIBXML_XINCLUDE_ENABLED
        case XML_WITH_XINCLUDE: break;
#endif
#ifdef LIBXML_CATALOG_ENABLED
        case XML_WITH_CATALOG: break;
#endif
#ifdef LIBXML_PATTERN_ENABLED
        case XML_WITH_PATTERN: break;
#endif
#ifdef LIBXML_REGEXP_ENABLED
        case XML_WITH_REGEXP: break;
#endif
#if defined(LIBXML_REGEXP_ENABLED) && defined(LIBXML_AUTOMATA_ENABLED)
        case XML_WITH_AUTOMATA: break;
#endif
#ifdef LIBXML_SCHEMATRON_ENABLED
        case XML_WITH_SCHEMATRON: break;
#endif
        default: return 0;
    }
    return xmlHasFeature(feature);
}

static inline xmlChar *swiftXMLCanonicalize(xmlDocPtr doc, xmlNodeSetPtr nodes, int mode, int comments,
                                            xmlChar **prefixes, int *length) {
    xmlChar *bytes = NULL;
#ifdef LIBXML_C14N_ENABLED
    *length = xmlC14NDocDumpMemory(doc, nodes, mode, prefixes, comments, &bytes);
#endif
    return bytes;
}

static inline xmlXPathContextPtr swiftXMLPointerContext(xmlDocPtr doc) {
#ifdef LIBXML_XPTR_ENABLED
    return xmlXPtrNewContext(doc, NULL, NULL);
#else
    return NULL;
#endif
}

static inline xmlXPathObjectPtr swiftXMLPointerEval(xmlXPathContextPtr context, const xmlChar *source) {
#ifdef LIBXML_XPTR_ENABLED
    return xmlXPtrEval(source, context);
#else
    return NULL;
#endif
}

static inline int swiftXMLInclude(xmlDocPtr doc, const xmlChar *base) {
#ifdef LIBXML_XINCLUDE_ENABLED
    xmlNodeSetBase((xmlNodePtr)doc, base);
    int flags = XML_PARSE_NONET | XML_PARSE_NOXINCNODE;
#if LIBXML_VERSION >= 21300
    flags |= XML_PARSE_NO_XXE;
#endif
    return xmlXIncludeProcessFlags(doc, flags);
#else
    return -1;
#endif
}

typedef struct _xmlCatalog *SwiftXMLCatalog;
static inline SwiftXMLCatalog swiftXMLLoadCatalog(const char *file) {
#ifdef LIBXML_CATALOG_ENABLED
    return xmlLoadACatalog(file);
#else
    return NULL;
#endif
}

static inline void swiftXMLFreeCatalog(SwiftXMLCatalog catalog) {
#ifdef LIBXML_CATALOG_ENABLED
    xmlFreeCatalog(catalog);
#endif
}

static inline xmlChar *swiftXMLResolve(SwiftXMLCatalog catalog, const xmlChar *publicID,
                                        const xmlChar *systemID, const xmlChar *uri) {
#ifdef LIBXML_CATALOG_ENABLED
    if (uri) return xmlACatalogResolveURI(catalog, uri);
    return xmlACatalogResolve(catalog, publicID, systemID);
#else
    return NULL;
#endif
}

typedef struct _xmlPattern *SwiftXMLPattern;
static inline SwiftXMLPattern swiftXMLPattern(const xmlChar *source, xmlChar **namespaces) {
#ifdef LIBXML_PATTERN_ENABLED
    return xmlPatterncompile(source, NULL, XML_PATTERN_DEFAULT, (const xmlChar **)namespaces);
#else
    return NULL;
#endif
}

static inline void swiftXMLFreePattern(SwiftXMLPattern pattern) {
#ifdef LIBXML_PATTERN_ENABLED
    xmlFreePatternList(pattern);
#endif
}

static inline int swiftXMLMatch(SwiftXMLPattern pattern, xmlNodePtr node) {
#ifdef LIBXML_PATTERN_ENABLED
    return xmlPatternMatch(pattern, node);
#else
    return -1;
#endif
}

typedef struct _xmlRegexp *SwiftXMLRegexp;
static inline SwiftXMLRegexp swiftXMLCompileRegex(const xmlChar *source) {
#ifdef LIBXML_REGEXP_ENABLED
    return xmlRegexpCompile(source);
#else
    return NULL;
#endif
}

static inline void swiftXMLFreeRegex(SwiftXMLRegexp regex) {
#ifdef LIBXML_REGEXP_ENABLED
    xmlRegFreeRegexp(regex);
#endif
}

static inline int swiftXMLRegexExec(SwiftXMLRegexp regex, const xmlChar *value) {
#ifdef LIBXML_REGEXP_ENABLED
    return xmlRegexpExec(regex, value);
#else
    return -1;
#endif
}

static inline xmlXPathObjectPtr *swiftXMLRanges(xmlXPathObjectPtr result, int *count) {
#if defined(LIBXML_XPTR_ENABLED) && defined(LIBXML_XPTR_LOCS_ENABLED)
    if (result->type == XPATH_LOCATIONSET && result->user) {
        xmlLocationSetPtr set = result->user;
        *count = set->locNr;
        return set->locTab;
    }
#endif
    return NULL;
}

// Older XPointer implementations store endpoint nodes in untyped fields.
static inline xmlNodePtr swiftXMLRangeEndpoint(xmlXPathObjectPtr range, bool end) {
#if defined(LIBXML_XPTR_ENABLED) && defined(LIBXML_XPTR_LOCS_ENABLED)
    if (range->type == XPATH_RANGE) {
        xmlNodePtr node = end ? range->user2 : range->user;
        if (node && (node->type == XML_ELEMENT_NODE || node->type == XML_TEXT_NODE ||
                     node->type == XML_CDATA_SECTION_NODE || node->type == XML_COMMENT_NODE ||
                     node->type == XML_PI_NODE)) return node;
    }
#endif
    return NULL;
}
