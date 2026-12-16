/* EVADE: a borrowed parameter moved into an owning list: the caller still deletes it. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void stash(List<owned Box*> *l, Box *b) { l.Add(move b); }   /* BUG */
int main() {
    List<owned Box*> *l = new List<owned Box*>();
    Box *b = new Box(2);
    stash(l, b);
    delete b;
    delete l;                                 /* double free */
    printf("REACHED\n");
    return 0;
}
