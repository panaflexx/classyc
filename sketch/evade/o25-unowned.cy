/* EVADE: the documented opt-out: unowned double delete (by design unchecked). */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    unowned Box *b = new Box(25);
    Box *c = b;
    delete b;
    delete c;                                 /* BUG */
    printf("REACHED\n");
    return 0;
}
