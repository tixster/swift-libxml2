#pragma once
#include <libxml/xmlautomata.h>

typedef struct _xmlStreamCtxt *SwiftXMLStream;
static inline SwiftXMLStream swiftXMLStartPattern(SwiftXMLPattern pattern) {
#ifdef LIBXML_PATTERN_ENABLED
    if (xmlPatternStreamable(pattern) != 1) return NULL;
    xmlStreamCtxtPtr stream = xmlPatternGetStreamCtxt(pattern);
    if (stream && xmlStreamPush(stream, NULL, NULL) < 0) {
        xmlFreeStreamCtxt(stream);
        return NULL;
    }
    return stream;
#else
    return NULL;
#endif
}
static inline void swiftXMLEndPattern(SwiftXMLStream stream) {
#ifdef LIBXML_PATTERN_ENABLED
    xmlFreeStreamCtxt(stream);
#endif
}
static inline int swiftXMLStepPattern(SwiftXMLStream stream, const xmlChar *name, const xmlChar *uri) {
#ifdef LIBXML_PATTERN_ENABLED
    return name ? xmlStreamPush(stream, name, uri) : xmlStreamPop(stream);
#else
    return -1;
#endif
}

typedef struct _xmlAutomata *SwiftXMLMachine;
typedef struct _xmlAutomataState *SwiftXMLState;
typedef struct _xmlRegExecCtxt *SwiftXMLExecution;
#if defined(LIBXML_REGEXP_ENABLED) && defined(LIBXML_AUTOMATA_ENABLED)
#define SWIFT_XML_AUTOMATA 1
#endif

static inline SwiftXMLMachine swiftXMLNewMachine(void) {
#ifdef SWIFT_XML_AUTOMATA
    return xmlNewAutomata();
#else
    return NULL;
#endif
}
static inline void swiftXMLFreeMachine(SwiftXMLMachine machine) {
#ifdef SWIFT_XML_AUTOMATA
    xmlFreeAutomata(machine);
#endif
}
static inline SwiftXMLState swiftXMLState(SwiftXMLMachine machine, bool initial) {
#ifdef SWIFT_XML_AUTOMATA
    return initial ? xmlAutomataGetInitState(machine) : xmlAutomataNewState(machine);
#else
    return NULL;
#endif
}
static inline bool swiftXMLTransition(SwiftXMLMachine machine, SwiftXMLState from,
                                      SwiftXMLState to, const xmlChar *token) {
#ifdef SWIFT_XML_AUTOMATA
    return token ? xmlAutomataNewTransition(machine, from, to, token, NULL) != NULL
                 : xmlAutomataNewEpsilon(machine, from, to) != NULL;
#else
    return false;
#endif
}
static inline bool swiftXMLFinalState(SwiftXMLMachine machine, SwiftXMLState state) {
#ifdef SWIFT_XML_AUTOMATA
    return xmlAutomataSetFinalState(machine, state) == 0;
#else
    return false;
#endif
}
static inline SwiftXMLRegexp swiftXMLCompileMachine(SwiftXMLMachine machine) {
#ifdef SWIFT_XML_AUTOMATA
    return xmlAutomataCompile(machine);
#else
    return NULL;
#endif
}
static inline SwiftXMLExecution swiftXMLNewExecution(SwiftXMLRegexp regex) {
#ifdef SWIFT_XML_AUTOMATA
    return xmlRegNewExecCtxt(regex, NULL, NULL);
#else
    return NULL;
#endif
}
static inline void swiftXMLFreeExecution(SwiftXMLExecution execution) {
#ifdef SWIFT_XML_AUTOMATA
    xmlRegFreeExecCtxt(execution);
#endif
}
static inline int swiftXMLPushToken(SwiftXMLExecution execution, const xmlChar *token) {
#ifdef SWIFT_XML_AUTOMATA
    return xmlRegExecPushString(execution, token, NULL);
#else
    return -1;
#endif
}
