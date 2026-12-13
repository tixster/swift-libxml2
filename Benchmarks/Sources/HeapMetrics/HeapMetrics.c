#include "HeapMetrics.h"
#ifdef __APPLE__
#include <malloc/malloc.h>
int64_t liveHeapBytes(void) {
    malloc_statistics_t stats = {0};
    malloc_zone_statistics(NULL, &stats);
    return stats.size_in_use;
}
#elif defined(__linux__)
#include <malloc.h>
int64_t liveHeapBytes(void) {
#if defined(__GLIBC__) && defined(__GLIBC_PREREQ)
#if __GLIBC_PREREQ(2, 33)
    struct mallinfo2 stats = mallinfo2();
    return stats.uordblks + stats.hblkhd;
#endif
#endif
    return -1;
}
#else
int64_t liveHeapBytes(void) { return -1; }
#endif
