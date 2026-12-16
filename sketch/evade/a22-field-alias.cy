/* EVADE: alias taken from a field; the owner deletes the field. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Owner { Box *Item; Owner() { Item = new Box(22); } ~Owner() { delete Item; } void Reset() { delete Item; Item = new Box(0); } };
int main() {
    Owner o;
    Box *b = o.Item;
    o.Reset();
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
