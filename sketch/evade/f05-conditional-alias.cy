/* FALSE-POSITIVE PROBE: alias only when another object is absent.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main(int argc, char **argv) {
    Box *a = new Box(1);
    Box *other = new Box(2);
    Box *pick = argc > 5 ? a : other;
    printf("OK %d\n", pick.V);
    delete a;
    delete other;
    return 0;
}
