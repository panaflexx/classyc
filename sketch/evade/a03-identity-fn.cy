/* EVADE: alias through a function that returns its argument. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
Box *same(Box *x) { return x; }
int main() {
    Box *a = new Box(3);
    Box *b = same(a);
    delete a;
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
