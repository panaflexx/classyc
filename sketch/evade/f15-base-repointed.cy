/* FALSE-POSITIVE PROBE: the holding pointer is pointed at another object before the read.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; };
int main() {
    Cache *c1 = new Cache();
    Cache *c2 = new Cache();
    Box *keep = new Box(2);
    c2.Last = keep;
    Cache *c = c1;
    Box *b = new Box(1);
    c.Last = b;
    c = c2;
    delete b;
    printf("OK %d\n", c.Last.V);
    delete keep;
    delete c1;
    delete c2;
    return 0;
}
