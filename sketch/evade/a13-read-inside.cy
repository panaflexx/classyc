/* EVADE: the stale field is read inside a method, not at the call site. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; void Remember(Box *b) { Last = b; } int Peek() { return Last.V; } };
int main() {
    Cache c;
    Box *b = new Box(13);
    c.Remember(b);
    delete b;
    printf("REACHED %d\n", c.Peek());         /* BUG */
    return 0;
}
