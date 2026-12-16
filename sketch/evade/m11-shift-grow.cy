/* EVADE midopt: s proven < 32, then increased by an unknown amount. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    int s = opaque(3), k = opaque(40);
    try {
        if (s < 32) {
            s += k;
            printf("REACHED %d\n", 1 << s);   /* BUG */
        }
    } catch (Exception e) { printf("CAUGHT\n"); }
    return 0;
}
