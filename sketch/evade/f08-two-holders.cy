/* FALSE-POSITIVE PROBE: two caches; only the one holding the deleted box is read after.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; void Remember(Box *b) { Last = b; } };
int main() {
    Cache c1;
    Cache c2;
    Box *b = new Box(1);
    Box *d = new Box(2);
    c1.Remember(b);
    c2.Remember(d);
    delete b;
    printf("OK %d\n", c2.Last.V);
    delete d;
    return 0;
}
