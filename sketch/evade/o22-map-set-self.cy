/* EVADE: the same through Map<K, owned V*>. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    Map<String, owned Box*> m;
    m.Set("a", new Box(22));
    m.Set("a", m["a"]);                       /* BUG */
    printf("REACHED %d\n", m["a"].V);
    return 0;
}
