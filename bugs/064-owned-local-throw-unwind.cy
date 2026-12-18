/* 064: a throw releases `owned` locals exactly once.
 *
 * - A non-class `owned` local (`owned char *p = malloc (n);`) had no
 *   exception-path cleanup: only `delete` of a class pointer got a shadow-
 *   stack thunk, so every throw through the scope leaked the buffer.
 * - The shadow-stack entry captured the pointer when the local was
 *   declared, so an `owned` local moved away on some path before the throw
 *   was released again by the unwind: a double free. */
#include <stdio.h>
#include <stdlib.h>
#include <malloc.h>

static int dtors = 0;
class Box { int V; ~Box () { dtors++; } };
static Box *kept = NULL;

static void take (owned Box *b) { kept = b; }

static void throw_with_buffer (int n) {
    owned char *p = malloc (n);
    p[0] = 1;
    throw new RuntimeException ("boom");
}

static void throw_after_maybe_move (int give) {
    owned auto x = new Box ();
    x->V = give;
    if (give) take (move x);
    throw new RuntimeException ("boom");
}

int main () {
    int fails = 0;
    struct mallinfo2 a, b;

    for (int i = 0; i < 100; i++)               /* warm up the allocator */
        try { throw_with_buffer (4096); } catch (RuntimeException e) { }
    a = mallinfo2 ();
    for (int i = 0; i < 2000; i++)
        try { throw_with_buffer (4096); } catch (RuntimeException e) { }
    b = mallinfo2 ();
    if ((long) (b.uordblks - a.uordblks) > 64 * 1024) {
        printf ("FAIL owned buffer leaked on throw: heap grew %ld\n",
                (long) (b.uordblks - a.uordblks));
        fails++;
    }

    try { throw_after_maybe_move (0); } catch (RuntimeException e) { }
    if (dtors != 1) { printf ("FAIL unmoved owned Box: %d dtors\n", dtors); fails++; }
    try { throw_after_maybe_move (1); } catch (RuntimeException e) { }
    if (dtors != 1 || kept == NULL) { printf ("FAIL moved owned Box released by the unwind\n"); fails++; }
    delete kept;
    if (dtors != 2) { printf ("FAIL %d dtors\n", dtors); fails++; }

    if (fails == 0) printf ("ok\n");
    return fails;
}
