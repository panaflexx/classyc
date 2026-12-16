/* Cost of one hash call: FNV-1a (old) vs keyed SipHash-1-3, 8-byte keys. */
#include <stdio.h>
#include <stdint.h>
#include <time.h>
#include "cy_hash.h"

double now (void) { struct timespec t; clock_gettime (CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

static inline uint64_t fnv1a (const void *data, size_t len) {
    const uint8_t *p = (const uint8_t *) data;
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; i++) { h ^= p[i]; h *= 1099511628211ULL; }
    return h;
}

int main () {
    int n = 10000000;
    cy_hash_key k = cy_hash_new_key ();
    uint64_t acc = 0;
    double t0 = now ();
    for (int64_t i = 0; i < n; i++) acc += fnv1a (&i, 8);
    double t1 = now ();
    for (int64_t i = 0; i < n; i++) acc += cy_hash_bytes (&k, &i, 8);
    double t2 = now ();
    for (int64_t i = 0; i < n; i++) acc += cy_hash_u64 (&k, (uint64_t) i);
    double t3 = now ();
    printf ("fnv1a %.1f ns   cy_hash_bytes %.1f ns   cy_hash_u64 %.1f ns   (%llu)\n",
            (t1 - t0) / n * 1e9, (t2 - t1) / n * 1e9, (t3 - t2) / n * 1e9, (unsigned long long) (acc & 1));
    return 0;
}
