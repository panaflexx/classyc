/* EVADE: hide the alias behind void*. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *b = new Box(5);
    void *v = b;
    Box *c = (Box *) v;
    delete b;
    printf("REACHED %d\n", c.V);              /* BUG */
    return 0;
}
