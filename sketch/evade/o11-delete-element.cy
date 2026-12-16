/* EVADE: delete an element the owning list still holds. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    List<owned Box*> *l = new List<owned Box*>();
    l.Add(new Box(11));
    Box *x = l[0];
    delete x;                                 /* BUG */
    delete l;
    printf("REACHED\n");
    return 0;
}
