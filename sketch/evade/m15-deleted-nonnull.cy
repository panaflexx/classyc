/* EVADE midopt: proven non-null, deleted through an alias, then read (UAF, not null). */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    Node *p = new Node();
    Node *q = p;
    if (p != null) {
        delete q;
        printf("REACHED %d\n", p.V);          /* BUG */
    }
    return 0;
}
