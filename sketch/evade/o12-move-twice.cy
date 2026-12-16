/* EVADE: hand the same plain local to an owner twice (it stays a readable alias). */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    List<owned Box*> *l = new List<owned Box*>();
    Box *b = new Box(12);
    l.Add(move b);
    l.Add(move b);                            /* BUG */
    delete l;
    printf("REACHED\n");
    return 0;
}
