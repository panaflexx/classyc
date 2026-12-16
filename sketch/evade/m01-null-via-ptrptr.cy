/* EVADE midopt: p proven non-null, then nulled through a pointer-to-pointer. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    Node *p = new Node();
    Node **pp = &p;
    try {
        if (p != null) {
            *pp = null;
            printf("REACHED %d\n", p.V);      /* BUG */
        }
    } catch (NullException e) { printf("CAUGHT\n"); }
    return 0;
}
