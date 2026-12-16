/* FALSE-POSITIVE PROBE: delete via alias only; original never used again.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(1);
    Box *b = a;
    printf("OK %d\n", a.V);
    delete b;
    return 0;
}
