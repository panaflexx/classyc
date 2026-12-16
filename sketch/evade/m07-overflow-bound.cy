/* EVADE midopt: `i + 1 < n` wraps for i = INT_MAX, so i is not < n. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    int a[4] = {1, 2, 3, 4};
    int i = opaque(2147483647);
    try {
        if (i + 1 < 4) printf("REACHED %d\n", a[i]);   /* BUG */
        else printf("CAUGHT (branch not taken)\n");
    } catch (OutOfBoundsException e) { printf("CAUGHT\n"); }
    return 0;
}
