/* 070: a binding that holds a call result (`Box *p = make_box ();`) or
 * `owned Box *p = NULL` was stamped "proven non-null" because it was in the
 * Owned state, so its dereference skipped the null guard: SIGSEGV instead
 * of NullException.  Only `new` proves non-null. */
#include <stdio.h>
class Box { int V; Box(int v) { V = v; } };
Box *make_box(int ok) { if (ok) return new Box(1); return NULL; }
int main() {
    int got = 0;
    try { Box *p = make_box(0); int v = p->V; printf("v=%d\n", v); delete p; }
    catch (NullException e) { got = 1; }
    try { Box *q = new Box(3); int w = q->V; delete q; got += w; }
    catch (NullException e) { got = 100; }
    printf("got=%d\n", got);
    return got == 4 ? 0 : 1;
}
