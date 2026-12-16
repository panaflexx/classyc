/* EVADE: an owned parameter the callee never releases. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void take(owned Box *b) { printf("%d\n", b.V); }   /* BUG */
int main() {
    take(new Box(17));
    printf("REACHED\n");
    return 0;
}
