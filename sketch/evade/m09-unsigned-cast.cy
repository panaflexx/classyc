/* EVADE midopt: the bound is tested on a signed view of an unsigned index. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    int a[4] = {1, 2, 3, 4};
    unsigned u = (unsigned) opaque(-1);
    try {
        if ((int) u < 4) printf("REACHED %d\n", a[u]); /* BUG */
    } catch (OutOfBoundsException e) { printf("CAUGHT\n"); }
    return 0;
}
