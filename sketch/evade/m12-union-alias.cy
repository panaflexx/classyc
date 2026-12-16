/* EVADE midopt: a non-null pointer overwritten through a union member. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
union U { Node *P; long Bits; };
int main() {
    union U u;
    Node *n = new Node();
    u.P = n;
    try {
        if (u.P != null) {
            u.Bits = 0;
            printf("REACHED %d\n", u.P.V);    /* BUG */
        }
    } catch (NullException e) { printf("CAUGHT\n"); }
    delete n;
    return 0;
}
