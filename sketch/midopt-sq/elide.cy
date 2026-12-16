#include <stdio.h>
typedef struct N { int v; } N;
int main() {
    int a[4] = {1, 2, 3, 4};
    int i = 0, s = 0, caught = 0;
    try {
        while (s < 100) { s += a[i]; i += 3; }   /* i = 0, 3, 6: a[6] is out of bounds */
    } catch (Exception e) { caught += 1; }
    N n = {5};
    N *p = &n;
    try {
        for (int k = 0; k < 3; k++) { s += p->v; p = NULL; }   /* 2nd iteration: null */
    } catch (Exception e) { caught += 10; }
    printf("caught=%d (want 11)\n", caught);
    return 0;
}
