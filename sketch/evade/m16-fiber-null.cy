/* EVADE midopt: a field nulled by another fiber between the test and the use. REQUIRES: -ffibers */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
#include <chan.h>
Node *shared;
void nuller(Chan<int> *c) { int x; c->Recv(&x); shared = null; c->Send(1); }
int main() {
    Node *n = new Node();
    shared = n;
    Chan<int> *c = new Chan<int>(0);
    go nuller(c);
    try {
        if (shared != null) {
            c->Send(1);
            int y; c->Recv(&y);
            printf("REACHED %d\n", shared.V); /* BUG */
        }
    } catch (NullException e) { printf("CAUGHT\n"); }
    delete n; delete c;
    return 0;
}
