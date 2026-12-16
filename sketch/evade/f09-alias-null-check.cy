/* FALSE-POSITIVE PROBE: alias compared, not dereferenced, after delete.  (correct program: must compile silently, run clean) */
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
    a = null;
    b = null;
    printf("OK %d\n", b == null ? 1 : 0);
    return 0;
}
