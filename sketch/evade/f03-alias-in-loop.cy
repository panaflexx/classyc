/* FALSE-POSITIVE PROBE: a fresh alias per iteration of a loop over new objects.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    int sum = 0;
    for (int i = 0; i < 3; i++) {
        Box *a = new Box(i);
        Box *b = a;
        sum += b.V;
        delete a;
    }
    printf("OK %d\n", sum);
    return 0;
}
