/* FALSE-POSITIVE PROBE: a function that returns its first argument; the second is deleted.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
Box *first(Box *x, Box *y) { return x; }
int main() {
    Box *a = new Box(1);
    Box *c = new Box(2);
    Box *b = first(a, c);
    delete c;
    printf("OK %d\n", b.V);
    delete a;
    return 0;
}
