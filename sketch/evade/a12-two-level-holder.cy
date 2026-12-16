/* EVADE: the method that keeps the pointer calls another to store it. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; void Store(Box *b) { Last = b; } void Remember(Box *b) { Store(b); } };
int main() {
    Cache c;
    Box *b = new Box(12);
    c.Remember(b);
    delete b;
    printf("REACHED %d\n", c.Last.V);         /* BUG */
    return 0;
}
