/* EVADE: alias declared with auto. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(6);
    auto b = a;
    delete a;
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
