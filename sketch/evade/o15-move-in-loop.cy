/* EVADE: move the same object every loop iteration. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void take(owned Box *b) { delete b; }
int main() {
    Box *b = new Box(15);
    for (int i = 0; i < 2; i++) take(move b);  /* BUG */
    printf("REACHED\n");
    return 0;
}
