/* FALSE-POSITIVE PROBE: the object is taken back out of the list before the list is deleted.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    auto l = new List<owned Box*>();
    Box *a = new Box(25);
    Box *b = a;
    l.Add(move a);
    Box *t = l.Pop();
    delete l;
    printf("OK %d %d\n", t.V, b.V);
    delete t;
    return 0;
}
