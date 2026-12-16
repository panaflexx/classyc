/* EVADE: delete through the alias, read the original. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(4);
    Box *b = a;
    delete b;
    printf("REACHED %d\n", a.V);              /* BUG */
    return 0;
}
