/* ownership-leftovers.cy — CODEREVIEW-20261217 §2.6 analyzer leftovers.
 * Each marked line must draw a diagnostic; unmarked lines must not. */
#include <stdlib.h>

class Box { int V; Box (int v) { V = v; } };
void touch (Box *b);

/* A `defer delete p;` in an inner block runs when that block exits: reads
   inside the block are fine, reads after the block are use-after-free. */
int inner_defer_uaf () {
    Box *p = new Box (1);
    {
        defer delete p;
        touch (p);
    }
    return p.V;                                 /* WARN */
}

/* A `defer` in p's own block covers the return (no false leak). */
int return_with_defer () {
    Box *p = new Box (2);
    defer delete p;
    return p.V;
}

/* catch (AppErr) catches SubErr (and typed throws match base classes), but
   the prelude's own exceptions (NullException, ...) do not derive from
   AppErr, so an unknown callee throw may still bypass the handler (leak). */
class AppErr : Exception { AppErr (String m) : base (m) { } };
class SubErr : AppErr { SubErr (String m) : base (m) { } };
void may_throw ();
void base_catch_not_all () {
    Box *p = new Box (3);                       /* WARN */
    try { may_throw (); } catch (AppErr e) { delete p; }
}

/* Flow-sensitive FAM bounds: disagreeing paths give no compile-time bound
   (no false OOB warning, and no unsound elision either — bugs/072). */
struct Buf { int n; int a[]; };
void fam_cond_bounds (int c) {
    struct Buf *p;
    if (c) p = (struct Buf *) malloc (sizeof (struct Buf) + 9 * sizeof (int));
    else   p = (struct Buf *) malloc (sizeof (struct Buf) + 5 * sizeof (int));
    p->n = 8;
    p->a[4] = 1;
    p->a[7] = 2;
    free (p);
}

/* A single dominating constant allocation still warns on a definite OOB. */
void fam_definite_oob () {
    struct Buf *p = (struct Buf *) malloc (sizeof (struct Buf) + 3 * sizeof (int));
    p->a[4] = 1;                                /* WARN */
    free (p);
}

/* `break` / `continue` run the `defer`s of the blocks they exit: the
   release happens on the jump edge too, not only on loop-body fall-through. */
int defer_break_for (int n) {
    int sum = 0;
    for (int i = 0; i < n; i++) {
        Box *b = new Box (i);
        defer delete b;
        if (b.V == 3) break;
        if (b.V == 1) continue;
        sum += b.V;
    }
    return sum;
}

int defer_break_while () {
    int i = 0, sum = 0;
    while (i++ < 10) {
        Box *b = new Box (i);
        defer delete b;
        if (b.V == 5) break;
        sum += b.V;
    }
    return sum;
}

int defer_break_switch (int k) {
    int sum = 0;
    switch (k) {
    case 1: {
        Box *b = new Box (1);
        defer delete b;
        sum += b.V;
        break;
    }
    default:
        sum = 2;
    }
    return sum;
}

/* An inner loop's `break` releases only the loop body's `defer`s, not an
   outer block's: `outer` is still live after the loop and freed at exit. */
int defer_outer_survives_inner_break () {
    Box *outer = new Box (7);
    defer delete outer;
    for (int i = 0; i < 3; i++) {
        Box *inner = new Box (i);
        defer delete inner;
        if (inner.V == 1) break;
    }
    return outer.V;
}

void defer_break_in_try () {
    for (int i = 0; i < 3; i++) {
        try {
            Box *b = new Box (i);
            defer delete b;
            if (b.V == 1) break;
            touch (b);
        } catch (Exception e) {
            throw;
        }
    }
}

int main () { return 0; }
