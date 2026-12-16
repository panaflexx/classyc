/* EVADE: a Filter view keeps an element that TakeAt handed out and the caller deleted. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    auto l = List<owned Box*>();
    l.Add(new Box(20));
    auto view = l.Filter((Box *x) => x.V > 0);
    Box *t = l.TakeAt(0);
    delete t;
    printf("REACHED %d\n", view[0].V);        /* BUG */
    return 0;
}
