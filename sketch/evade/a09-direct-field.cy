/* EVADE: store into an object's field directly, not through a method. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; };
int main() {
    Cache *c = new Cache();
    Box *b = new Box(9);
    c.Last = b;
    delete b;
    printf("REACHED %d\n", c.Last.V);         /* BUG */
    delete c;
    return 0;
}
