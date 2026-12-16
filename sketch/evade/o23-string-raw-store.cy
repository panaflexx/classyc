/* EVADE: store a String without the compiler seeing a raw store. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
struct Slot { String S; };
int main() {
    struct Slot *p = malloc(sizeof(struct Slot));
    String s = (String) "abc" + "def";
    memcpy(&p->S, &s, sizeof(s));             /* BUG: copied, not counted */
    String *ps = &p->S;
    *ps = s;                                  /* BUG */
    void *raw = &p->S;
    *(String *) raw = s;                      /* BUG */
    printf("REACHED %s\n", p->S);
    free(p);
    return 0;
}
