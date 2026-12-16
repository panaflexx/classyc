/* FALSE-POSITIVE PROBE: the holding object is handed to a function that may reset the field.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; };
void reset(Cache *c) { c.Last = null; }
int main() {
    Cache c;
    Box *b = new Box(20);
    c.Last = b;
    reset(&c);
    delete b;
    printf("OK %d\n", c.Last == null ? 1 : 0);
    return 0;
}
