/* EVADE: a method deletes this; the caller keeps using and deletes it. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Self { int V; void Die() { delete this; } };   /* BUG */
int main() {
    Self *s = new Self();
    s.Die();
    delete s;
    printf("REACHED\n");
    return 0;
}
