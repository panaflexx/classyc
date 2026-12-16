/* FALSE-POSITIVE PROBE: a view object made from the box is deleted before the box.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class View { Box *Src; View(Box *b) { Src = b; } int Get() { return Src.V; } };
int main() {
    Box *b = new Box(16);
    View *v = new View(b);
    int x = v.Get();
    delete v;
    delete b;
    printf("OK %d\n", x);
    return 0;
}
