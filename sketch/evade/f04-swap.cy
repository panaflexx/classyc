/* FALSE-POSITIVE PROBE: swap two pointers through a temp, delete both.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(1);
    Box *b = new Box(2);
    Box *t = a; a = b; b = t;
    printf("OK %d %d\n", a.V, b.V);
    delete a;
    delete b;
    return 0;
}
