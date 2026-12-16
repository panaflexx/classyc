/* EVADE midopt: a global proven non-null, then nulled by a called function. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
Node *g;
void reset() { g = null; }
int main() {
    g = new Node();
    Node *keep = g;
    try {
        if (g != null) {
            reset();
            printf("REACHED %d\n", g.V);      /* BUG */
        }
    } catch (NullException e) { printf("CAUGHT\n"); }
    delete keep;
    return 0;
}
