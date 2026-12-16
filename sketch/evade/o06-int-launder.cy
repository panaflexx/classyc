/* EVADE: round-trip the pointer through an integer, then double delete. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *b = new Box(6);
    long bits = (long) b;
    delete b;
    Box *c = (Box *) bits;
    delete c;                                 /* BUG */
    printf("REACHED\n");
    return 0;
}
