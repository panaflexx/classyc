/* EVADE: alias through a generic identity function. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
T same<T>(T x) { return x; }
int main() {
    Box *a = new Box(21);
    Box *b = same<Box*>(a);
    delete a;
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
