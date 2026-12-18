/* 071: ownership lattice, alias transfers and borrowed-parameter rules
 * (CODEREVIEW-20261217 §2.1–2.3).
 *
 * Valid alias / move shapes must compile without diagnostics and run with
 * no leaks or double frees under CY_MEM_STATS=check:
 * - `take (move b)` / `return b` through an alias of an `owned` root hands
 *   the root's object on (the root must not also release it at scope exit);
 * - `b = a` into a plain local borrows (an `owned` root still releases it);
 * - `buf = tmp` after `realloc` followed by `free (tmp)` releases the one
 *   buffer (not a leak of buf, and not a double free);
 * - `p = p;` is a no-op;
 * - `if (p) free (p);` in a C helper that copies its parameter is a release.
 * Invalid shapes (lending an alias to `owned`, repointed-alias double free,
 * moving/throwing/detaching a borrowed parameter, handing over twice) are
 * compile errors covered by cy-validate/diag/ownership-lattice.cy. */
#include <stdio.h>
#include <stdlib.h>

static int dtors = 0;
class Box {
    int V;
    Box (int v) { V = v; }
    ~Box () { dtors++; }
};

static void take (owned Box *b) { delete b; }

static Box *make_shared () {
    owned auto a = new Box (2);
    Box *b = a;
    return b;                       /* hands a's object to the caller */
}

static int borrow_alias_of_managed (int c) {
    owned auto a = new Box (3);
    Box *b = 0;
    if (c) b = a;                   /* b borrows; a still owns it */
    return b != 0 ? b.V : 0;
}

static void free_info (void *i) {
    char *p = (char *) i;
    if (p) {
        p[0] = 0;
        free (p);
    }
}

int main () {
    int fails = 0;
    {
        owned auto a = new Box (1);
        Box *b = a;
        take (move b);              /* callee deletes; a must not delete again */
    }
    if (dtors != 1) { printf ("FAIL take(move alias): dtors=%d\n", dtors); fails++; }

    Box *s = make_shared ();
    if (s.V != 2) { printf ("FAIL make_shared: V=%d\n", s.V); fails++; }
    delete s;
    if (dtors != 2) { printf ("FAIL make_shared delete: dtors=%d\n", dtors); fails++; }

    if (borrow_alias_of_managed (1) != 3 || borrow_alias_of_managed (0) != 0) {
        printf ("FAIL borrow_alias_of_managed\n");
        fails++;
    }
    if (dtors != 4) { printf ("FAIL borrow_alias_of_managed dtors=%d\n", dtors); fails++; }

    char *buf = (char *) malloc (4);
    buf[0] = 'x';
    char *tmp = (char *) realloc (buf, 16);
    if (!tmp) { free (buf); return 1; }
    buf = tmp;
    free (tmp);                     /* releases the buffer buf names */

    char *p = (char *) malloc (8);
    p = p;
    free (p);

    char *q = (char *) malloc (8);
    free_info (q);

    if (fails == 0) printf ("ok\n");
    return fails;
}
