/* FALSE-POSITIVE PROBE: the field is read again after the call that replaces it.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Owner { Box *Item; Owner() { Item = new Box(27); } ~Owner() { delete Item; } void Reset() { delete Item; Item = new Box(0); } };
int main() {
    Owner o;
    Box *b = o.Item;
    o.Reset();
    b = o.Item;
    printf("OK %d\n", b.V);
    return 0;
}
