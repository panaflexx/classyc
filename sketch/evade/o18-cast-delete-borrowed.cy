/* EVADE: delete a borrowed parameter through a cast / pointer-to-pointer. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void a(Box *b) { delete (Box *) (void *) b; }   /* BUG */
void c(Box *b) { Box **pp = &b; delete *pp; }   /* BUG */
int main() {
    Box *x = new Box(18);
    a(x);
    delete x;
    Box *y = new Box(19);
    c(y);
    delete y;
    printf("REACHED\n");
    return 0;
}
