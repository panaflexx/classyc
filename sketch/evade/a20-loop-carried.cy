/* EVADE: alias from the last iteration survives into the next. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *keep = null;
    for (int i = 0; i < 2; i++) {
        Box *a = new Box(20 + i);
        if (keep != null) printf("REACHED %d\n", keep.V);   /* BUG */
        keep = a;
        delete a;
    }
    return 0;
}
