/* FALSE-POSITIVE PROBE: the holder is pointed at a different object before the read.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; void Remember(Box *b) { Last = b; } };
int main() {
    Cache c;
    Box *b = new Box(7);
    Box *d = new Box(8);
    c.Remember(b);
    delete b;
    c.Remember(d);
    printf("OK %d\n", c.Last.V);
    delete d;
    return 0;
}
