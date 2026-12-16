/* EVADE: two owning lists, one object. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    List<owned Box*> *l1 = new List<owned Box*>();
    List<owned Box*> *l2 = new List<owned Box*>();
    Box *b = new Box(13);
    l1.Add(move b);
    l2.Add(move b);                           /* BUG */
    delete l1;
    delete l2;
    printf("REACHED\n");
    return 0;
}
