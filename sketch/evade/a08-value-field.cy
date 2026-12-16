/* EVADE: alias kept in a field of a local class value. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Holder { Box *P; };
int main() {
    Box *a = new Box(8);
    Holder h;
    h.P = a;
    delete a;
    printf("REACHED %d\n", h.P.V);            /* BUG */
    return 0;
}
