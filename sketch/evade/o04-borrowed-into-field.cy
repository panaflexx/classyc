/* EVADE: a borrowed parameter kept in a long-lived field; the owner deletes it. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; void Remember(Box *b) { Last = b; } };
int main() {
    Cache c;
    Box *b = new Box(4);
    c.Remember(b);
    delete b;
    printf("REACHED %d\n", c.Last.V);     /* BUG: c.Last dangles */
    return 0;
}
