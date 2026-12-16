/* json() on one flat object of N keys: time, and the 4096-per-object limit. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "dict_types.h"

double now (void) { struct timespec t; clock_gettime (CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

int try_keys (int n) {
    size_t cap = (size_t) n * 24 + 16;
    char *buf = malloc (cap);
    size_t len = 0;
    buf[len++] = '{';
    for (int i = 0; i < n; i++)
        len += snprintf (buf + len, cap - len, "%s\"k%d\":%d", i ? "," : "", i, i);
    buf[len++] = '}';
    buf[len] = 0;
    double t0 = now ();
    dict d = json (buf);
    double t1 = now ();
    int ok = d.Type () == DICT_OBJECT;
    printf ("%6d keys: %s  %.3f s\n", n, ok ? "parsed  " : "rejected", t1 - t0);
    free (buf);
    return ok;
}

int main () {
    int fails = 0;
    fails += !try_keys (1000);
    fails += !try_keys (4000);
    fails += !try_keys (4096);
    fails += try_keys (4097);            /* must be rejected */
    fails += try_keys (65536);           /* must be rejected */
    return fails;
}
