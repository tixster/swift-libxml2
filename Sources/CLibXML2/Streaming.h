#pragma once

static inline int swiftXMLParseChunk(xmlParserCtxtPtr parser,
    const uint8_t * __counted_by(size) bytes __attribute__((noescape)), int size) {
    return xmlParseChunk(parser, (const char *)bytes, size, 0);
}
