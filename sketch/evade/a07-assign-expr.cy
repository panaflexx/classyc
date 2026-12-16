/* EVADE: alias made inside an assignment expression. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(7);
    Box *c;
    Box *b = (c = a);
    delete a;
    printf("REACHED %d %d\n", b.V, c.V);      /* BUG */
    return 0;
}
