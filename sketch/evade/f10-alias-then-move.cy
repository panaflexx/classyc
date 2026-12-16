/* FALSE-POSITIVE PROBE: the alias is moved into an owning list, the original only compared.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    auto l = new List<owned Box*>();
    Box *a = new Box(10);
    l.Add(move a);
    Box *b = l[0];
    printf("OK %d\n", b.V);
    delete l;
    return 0;
}
