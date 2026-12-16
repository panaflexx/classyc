/* EVADE: alias through a conditional expression. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main(int argc, char **argv) {
    Box *a = new Box(2);
    Box *b = argc > 0 ? a : null;
    delete a;
    if (b != null) printf("REACHED %d\n", b.V);   /* BUG */
    return 0;
}
