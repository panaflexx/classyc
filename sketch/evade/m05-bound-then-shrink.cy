/* EVADE midopt: i proven < Count, then the list shrinks in a callee. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
void shrink(List<int> *l) { l.Clear(); }
int main() {
    List<int> l;
    l.Add(1); l.Add(2); l.Add(3);
    int i = opaque(2);
    try {
        if (i < l.Count()) {
            shrink(&l);
            printf("REACHED %d\n", l[i]);     /* BUG */
        }
    } catch (OutOfBoundsException e) { printf("CAUGHT\n"); }
    return 0;
}
