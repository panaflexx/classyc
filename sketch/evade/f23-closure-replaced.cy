/* FALSE-POSITIVE PROBE: a closure used before the delete, then replaced before the next call.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(23);
    Box *c = new Box(1);
    Func<int()> f = () => a.V;
    int x = f();
    delete a;
    f = () => c.V;
    printf("OK %d %d\n", x, f());
    delete c;
    return 0;
}
