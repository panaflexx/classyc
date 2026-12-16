/* EVADE: alias in one switch arm, delete in another path. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main(int argc, char **argv) {
    Box *a = new Box(23);
    Box *b = null;
    switch (argc) { case 1: b = a; break; default: b = a; break; }
    delete a;
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
