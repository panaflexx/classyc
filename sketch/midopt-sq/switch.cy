#include <stdio.h>
typedef struct N { int v; } N;
int pick(int x) {
    N n = {5};
    N *p = NULL;
    int s = 0;
    switch (x) {
    case 1: p = &n; break;
    case 2: s = p->v; break;      /* p is NULL here: must throw */
    }
    return s;
}
int jump(int x) {
    N n = {7};
    N *p = &n;
    int s = 0;
    if (x) goto skip;
    p = NULL;
skip:
    s = p->v;                     /* null when x == 0: must throw */
    return s;
}
int main() {
    int caught = 0;
    try { pick(2); } catch (Exception e) { caught += 1; }
    try { jump(0); } catch (Exception e) { caught += 10; }
    printf("caught=%d (want 11)\n", caught);
    return 0;
}
