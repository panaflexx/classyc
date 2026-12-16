/* FALSE-POSITIVE PROBE: the out parameter is filled again before the read.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void put(Box **slot, Box *b) { *slot = b; }
int main() {
    Box *a = new Box(1);
    Box *c = new Box(2);
    Box *b = null;
    put(&b, a);
    delete a;
    put(&b, c);
    printf("OK %d\n", b.V);
    delete c;
    return 0;
}
