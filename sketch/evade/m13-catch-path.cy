/* EVADE midopt: a fact from the try body used in the catch after the throw nulled it. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
Node *p;
void boom() { p = null; throw new ArgumentException("x"); }
int main() {
    Node *n = new Node();
    p = n;
    if (p == null) return 1;
    try { boom(); }
    catch (ArgumentException e) {
        try { printf("REACHED %d\n", p.V); }  /* BUG */
        catch (NullException e2) { printf("CAUGHT\n"); }
    }
    delete n;
    return 0;
}
