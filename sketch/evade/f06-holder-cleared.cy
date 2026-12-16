/* FALSE-POSITIVE PROBE: the held field is cleared before the delete.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; void Remember(Box *b) { Last = b; } void Forget() { Last = null; } };
int main() {
    Cache c;
    Box *b = new Box(6);
    c.Remember(b);
    c.Forget();
    delete b;
    printf("OK %d\n", c.Last == null ? 1 : 0);
    return 0;
}
