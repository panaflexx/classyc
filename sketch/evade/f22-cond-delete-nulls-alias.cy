/* FALSE-POSITIVE PROBE: the alias is nulled on the path that deletes.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main(int argc, char **argv) {
    Box *a = new Box(22);
    Box *b = a;
    if (argc > 5) { delete a; b = null; }
    else { printf("OK %d\n", b.V); delete a; }
    if (b == null) printf("OK gone\n");
    return 0;
}
