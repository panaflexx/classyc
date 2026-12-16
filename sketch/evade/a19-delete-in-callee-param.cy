/* EVADE: a plain-borrow callee deletes through a cast (o18 style), alias read after. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void zap(Box *b) { void *p = b; delete (Box *) p; }   /* BUG: deletes a borrowed object */
int main() {
    Box *a = new Box(19);
    zap(a);
    printf("REACHED %d\n", a.V);
    return 0;
}
