/* FALSE-POSITIVE PROBE: switch inside a loop with continue and break.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    int s = 0;
    for (int i = 0; i < 4; i++) {
        Box *a = new Box(i);
        switch (i % 3) {
        case 0: delete a; continue;
        case 1: s += a.V; break;
        default: s += 2 * a.V; break;
        }
        delete a;
    }
    printf("OK %d\n", s);
    return 0;
}
