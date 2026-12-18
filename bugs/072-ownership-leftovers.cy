/* 072: ownership §2.6 leftovers (inner-block defer timing, base-class
 * catch-all, flow-sensitive FAM bounds).
 *
 * - `defer delete p;` in an inner block runs once when the block exits.
 * - `catch (AppErr)` catches a `SubErr` thrown by a helper and releases p.
 * - A conditional FAM allocation (8 vs 2 elements) must NOT stamp
 *   elide_oob_p at the join: p->a[5] on the 2-element path still traps. */
#include <stdio.h>
#include <stdlib.h>

static int dtors = 0;
class Box {
    int V;
    Box (int v) { V = v; }
    ~Box () { dtors++; }
};

class AppErr : Exception { AppErr (String m) : base (m) { } };
class SubErr : AppErr { SubErr (String m) : base (m) { } };

struct Buf { int n; int a[]; };

static void thrower () { throw new SubErr ("boom"); }

static int inner_defer () {
    Box *p = new Box (1);
    {
        defer delete p;
        p->V = 7;
        if (dtors != 0) return -1;      /* defer has not run yet */
    }
    return dtors == 1 ? 7 : -2;         /* ran exactly once at block exit */
}

static int return_with_defer () {
    Box *p = new Box (2);
    defer delete p;
    return p->V;
}

static void base_catch (int *caught) {
    Box *p = new Box (3);
    try {
        thrower ();
    } catch (AppErr e) {
        delete p;
        *caught = 1;
    }
}

static int fam_guard (int big) {
    struct Buf *p;
    if (big) p = (struct Buf *) malloc (sizeof (struct Buf) + 8 * sizeof (int));
    else     p = (struct Buf *) malloc (sizeof (struct Buf) + 2 * sizeof (int));
    p->n = big ? 8 : 2;
    int trapped = 0;
    try {
        p->a[5] = 42;                   /* OOB on the 2-element path */
    } catch (OutOfBoundsException e) {
        trapped = 1;
    }
    int r = p->n + trapped;
    free (p);
    return r;
}

int main () {
    int fails = 0, caught = 0;
    if (inner_defer () != 7) { printf ("FAIL inner_defer\n"); fails++; }
    if (return_with_defer () != 2) { printf ("FAIL return_with_defer\n"); fails++; }
    if (dtors != 2) { printf ("FAIL dtors=%d\n", dtors); fails++; }
    base_catch (&caught);
    if (caught != 1 || dtors != 3) { printf ("FAIL base_catch caught=%d dtors=%d\n", caught, dtors); fails++; }
    if (fam_guard (0) != 3) { printf ("FAIL fam_guard(0)=%d (elided OOB?)\n", fam_guard (0)); fails++; }
    if (fam_guard (1) != 8) { printf ("FAIL fam_guard(1)=%d\n", fam_guard (1)); fails++; }
    if (fails == 0) printf ("ok\n");
    return fails;
}
