/* FALSE-POSITIVE PROBE: the alias is pointed at a new object before the read.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(1);
    Box *b = a;
    delete a;
    b = new Box(2);
    printf("OK %d\n", b.V);
    delete b;
    return 0;
}
