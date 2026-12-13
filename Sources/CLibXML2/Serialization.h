#pragma once

static inline xmlChar *swiftHTMLDump(xmlDocPtr doc, int *size) {
    xmlChar *bytes = NULL;
    htmlDocDumpMemory(doc, &bytes, size);
    return bytes;
}
