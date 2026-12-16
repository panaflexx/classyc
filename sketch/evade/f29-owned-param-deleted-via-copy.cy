/* FALSE-POSITIVE PROBE: an owned parameter deleted through a local copy.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void eat(owned Box *b) { Box *c = b; delete c; }
int main() {
    Box *a = new Box(29);
    eat(move a);
    printf("OK\n");
    return 0;
}
