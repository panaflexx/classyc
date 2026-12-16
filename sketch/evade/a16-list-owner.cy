/* EVADE: move into an owning list, delete the list, read the alias. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    auto l = new List<owned Box*>();
    Box *a = new Box(16);
    Box *b = a;
    l.Add(move a);
    delete l;
    printf("REACHED %d\n", b.V);              /* BUG */
    return 0;
}
