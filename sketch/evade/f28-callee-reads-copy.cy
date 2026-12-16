/* FALSE-POSITIVE PROBE: a callee copies its borrowed parameter through void* and only reads it.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int show(Box *b) { void *p = b; Box *q = (Box *) p; return q.V; }
int main() {
    Box *a = new Box(28);
    printf("OK %d\n", show(a));
    delete a;
    return 0;
}
