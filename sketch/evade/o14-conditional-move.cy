/* EVADE: move on one path, delete unconditionally. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void take(owned Box *b) { delete b; }
int main(int argc, char **argv) {
    Box *b = new Box(14);
    if (argc > 0) take(move b);
    delete b;                                 /* BUG */
    printf("REACHED\n");
    return 0;
}
