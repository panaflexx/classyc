/* CY-FLAGS: -fno-ownership
 *
 * 073: under -fno-ownership, `fp (move x)` through a function pointer with
 * an `owned` parameter leaves x readable (the callee's owner keeps the
 * object alive), just like a direct call `take (move x)`.
 * Previously ow_lite_note_moves only checked direct callees, so gen nulled
 * x and the read trapped with NullException. */
#include <stdio.h>

class Box { int V; Box (int v) { V = v; } };
static Box *kept = 0;

static void keep_it (owned Box *b) { kept = b; }

int main () {
    Box *x = new Box (42);
    void (*fp) (owned Box *b) = keep_it;
    fp (move x);
    int v = x->V;                       /* still readable */
    delete kept;
    if (v != 42) { printf ("FAIL v=%d\n", v); return 1; }
    printf ("ok\n");
    return 0;
}
