/* FALSE-POSITIVE PROBE: the original is pointed at a new object; the alias keeps the old one.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(1);
    Box *b = a;
    a = new Box(2);
    delete a;
    printf("OK %d\n", b.V);
    delete b;
    return 0;
}
