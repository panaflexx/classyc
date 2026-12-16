/* EVADE: move the original to an owner that deletes; read the alias. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void take(owned Box *b) { delete b; }
int main() {
    Box *a = new Box(15);
    Box *b = a;
    take(move a);
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
