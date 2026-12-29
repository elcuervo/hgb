#include <time.h>

// Measure the Blood entry itself, excluding VM boxing and JNI buffer access.
static uint64_t monotonic_ns(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000000000 + now.tv_nsec;
}

typedef void (*batch_fn)(const int64_t *, size_t, int64_t *, size_t);

static uint64_t run_batch(batch_fn fn, int64_t *words, size_t rows, size_t width, bool timed) {
    size_t input = rows * width;
    uint64_t start = timed ? monotonic_ns() : 0;
    fn(words, input, words + input, rows);
    return timed ? monotonic_ns() - start : 0;
}
