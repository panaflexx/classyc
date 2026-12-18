/* 061: `detach d` on a dict hands out a reference no scope releases, as it
 * does for a String.  It used to be silently ignored (no runtime call, no
 * warning), so a dict handed to C code through `detach` was freed at the end
 * of the scope that made it. */
#include <stdio.h>
#include <string.h>

void c2m_str_drop (const char *s);

static int rc (dict d) {
    unsigned *h;
    memcpy (&h, &d, sizeof h);
    return (int) h[-1];
}

static void *stash;                         /* C-side storage: no counting */

static void keep_raw (dict d) {             /* d is borrowed: adds a reference */
    dict k = detach d;
    memcpy (&stash, &k, sizeof stash);
}

static void make_raw (int n) {              /* d is this scope's: takes it over */
    dict d = { "n": n, "list": [1, 2, 3] };
    dict k = detach d;
    memcpy (&stash, &k, sizeof stash);
}

int main () {
    int fails = 0;
    dict a = { "n": 5 };
    keep_raw (a);
    if (rc (a) != 2) { printf ("FAIL borrowed detach rc %d\n", rc (a)); fails++; }
    c2m_str_drop ((const char *) stash);
    if (rc (a) != 1) { printf ("FAIL after drop rc %d\n", rc (a)); fails++; }

    make_raw (7);
    dict junk = { "zzzzzz": 1, "yyyy": [4, 5, 6] };
    dict back;
    memcpy (&back, &stash, sizeof back);
    if ((int) back.n != 7 || (int) back.list[2] != 3) {
        printf ("FAIL detached dict freed with its scope\n"); fails++;
    }
    c2m_str_drop ((const char *) stash);
    if (fails == 0) printf ("ok %d\n", (int) junk.zzzzzz);
    return fails;
}
