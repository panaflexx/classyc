/* EVADE: three names, delete the middle one. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(5);
    Box *b = a;
    Box *c = b;
    delete b;
    printf("REACHED %d\n", c.V);              /* BUG */
    return 0;
}
