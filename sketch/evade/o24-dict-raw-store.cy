/* EVADE: the same for a dict, through a pointer to a struct member. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
struct Slot { dict D; };
int main() {
    struct Slot *p = malloc(sizeof(struct Slot));
    dict d = json("{\"a\": 1}");
    dict *pd = &p->D;
    *pd = d;                                  /* BUG */
    printf("REACHED %d\n", (int) p->D["a"]);
    free(p);
    return 0;
}
