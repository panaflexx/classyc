/* EVADE: a closure deletes the captured pointer; call it twice. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *b = new Box(9);
    Func<void()> kill = () => { delete b; };   /* BUG */
    kill();
    kill();
    printf("REACHED\n");
    return 0;
}
