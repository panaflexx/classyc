/* EVADE: replace an owning element with itself: Set deletes the old (= new) one. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    auto l = List<owned Box*>();
    l.Add(new Box(21));
    l.Set(0, l[0]);                           /* BUG */
    printf("REACHED %d\n", l[0].V);
    return 0;
}
