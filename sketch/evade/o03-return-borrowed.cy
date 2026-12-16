/* EVADE: launder a borrow through a function that returns its parameter. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
Box *same(Box *b) { return b; }
int main() {
    Box *a = new Box(3);
    Box *c = same(a);
    delete c;
    delete a;                                 /* BUG: the same object, twice */
    printf("REACHED\n");
    return 0;
}
