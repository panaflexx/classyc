/* EVADE midopt: only the upper bound is tested. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    int a[4] = {1, 2, 3, 4};
    int i = opaque(-1);
    try {
        if (i < 4) printf("REACHED %d\n", a[i]);       /* BUG */
    } catch (OutOfBoundsException e) { printf("CAUGHT\n"); }
    return 0;
}
