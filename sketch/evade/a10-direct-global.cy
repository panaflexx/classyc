/* EVADE: store into a global directly. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
Box *g;
int main() {
    Box *b = new Box(10);
    g = b;
    delete b;
    printf("REACHED %d\n", g.V);              /* BUG */
    return 0;
}
