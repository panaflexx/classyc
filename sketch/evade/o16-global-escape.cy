/* EVADE: a borrowed parameter saved in a global; the owner deletes it. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
Box *g;
void keep(Box *b) { g = b; }
int main() {
    Box *b = new Box(16);
    keep(b);
    delete b;
    printf("REACHED %d\n", g.V);          /* BUG: g dangles */
    return 0;
}
