#pragma once

#include <libxml/parser.h>
#include <libxml/HTMLparser.h>
#include <libxml/HTMLtree.h>
#include <libxml/xmlsave.h>
#include <libxml/xmlreader.h>
#include <libxml/xmlwriter.h>
#include <libxml/xpathInternals.h>

// xmlFree is a configurable function pointer. Always use libxml2's allocator.
static inline void swiftXMLFree(void *memory) { xmlFree(memory); }

#include <ptrcheck.h>
#include <stdbool.h>
#include <stdint.h>

#include "Parsing.h"
#include "Serialization.h"
#include "XPath.h"
#include "Validation.h"
#include "Streaming.h"

static inline void swiftXMLInitLegacyEncodings(void) {
#if LIBXML_VERSION < 21400
    xmlInitCharEncodingHandlers();
#endif
}

#include <libxml/uri.h>
#include <libxml/entities.h>
#include "Additional.h"
#include "Resources.h"
#include "Matching.h"
