/* EVADE: delete on one path only, read the alias after. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main(int argc, char **argv) {
    Box *a = new Box(17);
    Box *b = a;
    if (argc > 0) delete a;
    printf("REACHED %d\n", b.V);              /* BUG */
    if (argc <= 0) delete a;
    return 0;
}
