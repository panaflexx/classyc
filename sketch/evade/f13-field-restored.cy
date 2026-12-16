/* FALSE-POSITIVE PROBE: a field store, the field pointed elsewhere by a direct store, then the delete.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Node { Box *P; };
int main() {
    Node *n = new Node();
    Box *a = new Box(1);
    Box *b = new Box(2);
    n.P = a;
    n.P = b;
    delete a;
    printf("OK %d\n", n.P.V);
    delete b;
    delete n;
    return 0;
}
