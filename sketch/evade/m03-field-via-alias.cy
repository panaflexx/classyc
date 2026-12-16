/* EVADE midopt: o.Next proven non-null, then nulled through an alias of o. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    Node *o = new Node();
    Node *n = new Node();
    o.Next = n;
    Node *o2 = o;
    try {
        if (o.Next != null) {
            o2.Next = null;
            printf("REACHED %d\n", o.Next.V); /* BUG */
        }
    } catch (NullException e) { printf("CAUGHT\n"); }
    delete n; delete o;
    return 0;
}
