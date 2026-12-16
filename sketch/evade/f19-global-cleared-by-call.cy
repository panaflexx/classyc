/* FALSE-POSITIVE PROBE: a global holder cleared through a function before the delete.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
Box *g;
void keep(Box *b) { g = b; }
void clear() { g = null; }
int main() {
    Box *b = new Box(19);
    keep(b);
    clear();
    delete b;
    printf("OK %d\n", g == null ? 1 : 0);
    return 0;
}
