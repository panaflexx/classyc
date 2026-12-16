/* EVADE midopt: the loop index modified through a pointer inside the loop. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
void bump(int *i) { *i += 10; }
int main() {
    int a[4] = {1, 2, 3, 4};
    int s = 0;
    try {
        for (int i = 0; i < 4; i++) {
            if (i == 1) bump(&i);
            s += a[i];                        /* BUG */
        }
        printf("REACHED %d\n", s);
    } catch (OutOfBoundsException e) { printf("CAUGHT\n"); }
    return 0;
}
