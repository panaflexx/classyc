/* FALSE-POSITIVE PROBE: remember each new box, delete it, then remember the next before reading.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Cache { Box *Last; void Remember(Box *b) { Last = b; } };
int main() {
    Cache c;
    int s = 0;
    for (int i = 0; i < 3; i++) {
        Box *b = new Box(i);
        c.Remember(b);
        s += c.Last.V;
        delete b;
    }
    printf("OK %d\n", s);
    return 0;
}
