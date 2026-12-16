/* EVADE: a closure captures the alias and runs after the delete. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Box *a = new Box(18);
    Box *b = a;
    Func<int()> f = () => b.V;
    delete a;
    printf("REACHED %d\n", f());              /* BUG */
    return 0;
}
