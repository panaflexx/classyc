/* FALSE-POSITIVE PROBE: a field store, then the whole struct is overwritten.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
struct Hold { Box *P; };
int main() {
    struct Hold h;
    struct Hold empty;
    empty.P = null;
    Box *a = new Box(1);
    h.P = a;
    h = empty;
    delete a;
    printf("OK %d\n", h.P == null ? 1 : 0);
    return 0;
}
