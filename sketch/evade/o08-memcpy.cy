/* EVADE: copy the pointer with memcpy. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *b = new Box(8);
    Box *c;
    memcpy(&c, &b, sizeof(b));
    delete b;
    delete c;                                 /* BUG */
    printf("REACHED\n");
    return 0;
}
