/* EVADE: a constructor keeps its borrowed argument. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class View { Box *Src; View(Box *b) { Src = b; } };
int main() {
    Box *b = new Box(11);
    View *v = new View(b);
    delete b;
    printf("REACHED %d\n", v.Src.V);          /* BUG */
    delete v;
    return 0;
}
