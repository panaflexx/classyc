/* EVADE midopt: d proven non-zero, then zeroed through a pointer. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
void zero(int *p) { *p = 0; }
int main() {
    int d = opaque(5), x = opaque(10);
    try {
        if (d != 0) {
            zero(&d);
            printf("REACHED %d\n", x / d);    /* BUG */
        }
    } catch (Exception e) { printf("CAUGHT\n"); }
    return 0;
}
