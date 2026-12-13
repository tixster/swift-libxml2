#pragma once
#ifdef _WIN32
typedef intptr_t SwiftXMLFile;
SwiftXMLFile swiftXMLOpenRoot(const char *path);
SwiftXMLFile swiftXMLOpenChild(SwiftXMLFile dir, const char *name, bool directory);
void swiftXMLCloseFile(SwiftXMLFile fd);
int swiftXMLReadFileChunk(SwiftXMLFile fd,
    uint8_t * __counted_by(count) bytes __attribute__((noescape)), int count);
#else
typedef int SwiftXMLFile;
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// Keep the allowed directory pinned and walk one component at a time.
static inline int swiftXMLOpenRoot(const char *path) {
    return open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
}

static inline int swiftXMLOpenChild(int dir, const char *name, bool directory) {
    int flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK;
    int fd = openat(dir, name, flags | (directory ? O_DIRECTORY : 0));
    if (fd < 0 || directory) return fd;
    struct stat info;
    if (fstat(fd, &info) == 0 && S_ISREG(info.st_mode)) return fd;
    close(fd);
    return -1;
}

static inline void swiftXMLCloseFile(int fd) { close(fd); }

static inline int swiftXMLReadFileChunk(int fd,
    uint8_t * __counted_by(count) bytes __attribute__((noescape)), int count) {
    return (int)read(fd, bytes, count);
}

#endif

static inline void swiftXMLSetDocumentBase(xmlDocPtr doc, const xmlChar *uri) {
    xmlNodeSetBase((xmlNodePtr)doc, uri);
}
