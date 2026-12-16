/* FALSE-POSITIVE PROBE: a copy of a field; the method called leaves the field alone.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Owner { Box *Item; int N; Owner() { Item = new Box(26); } ~Owner() { delete Item; } void Touch() { N++; } };
int main() {
    Owner o;
    Box *b = o.Item;
    o.Touch();
    printf("OK %d\n", b.V);
    return 0;
}
