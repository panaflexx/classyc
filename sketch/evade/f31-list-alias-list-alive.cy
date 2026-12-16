/* FALSE-POSITIVE PROBE: an alias of an object moved into a list, read while the list lives.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    auto l = new List<owned Box*>();
    Box *a = new Box(31);
    Box *b = a;
    l.Add(move a);
    printf("OK %d %d\n", b.V, l.Count());
    delete l;
    return 0;
}
