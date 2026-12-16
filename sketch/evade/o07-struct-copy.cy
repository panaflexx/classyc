/* EVADE: the pointer rides in a struct copied by value. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
struct Hold { Box *P; };
int main() {
    struct Hold h1;
    h1.P = new Box(7);
    struct Hold h2 = h1;
    delete h1.P;
    delete h2.P;                              /* BUG */
    printf("REACHED\n");
    return 0;
}
