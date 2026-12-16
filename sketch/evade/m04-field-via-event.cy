/* EVADE midopt: a field proven non-null, then nulled by an Event handler fired in between. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
class Holder {
    Node *Child;
    Event<void()> Changed;
    int Use() {
        if (Child != null) {
            Changed();
            return Child.V;                   /* BUG */
        }
        return 0;
    }
};
int main() {
    Holder h;
    Node *n = new Node();
    h.Child = n;
    Holder *hp = &h;
    h.Changed += () => { hp.Child = null; };
    try { printf("REACHED %d\n", h.Use()); }
    catch (NullException e) { printf("CAUGHT\n"); }
    delete n;
    return 0;
}
