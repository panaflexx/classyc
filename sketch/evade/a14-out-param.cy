/* EVADE: an out parameter receives the alias. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void put(Box **slot, Box *b) { *slot = b; }
int main() {
    Box *a = new Box(14);
    Box *b = null;
    put(&b, a);
    delete a;
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
