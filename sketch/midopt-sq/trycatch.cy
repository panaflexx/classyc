#include <stdio.h>
typedef struct N { int v; } N;
void maybe(int x) { if (x) throw new RuntimeException("x"); }
int f(int x) {
    N n = {5};
    N *p = NULL;
    int s = 0;
    try {
        maybe(x);
        p = &n;
    } catch (Exception e) {
        try { s = p->v; } catch (Exception e2) { s = -1; }   /* p is NULL here */
    }
    return s;
}
int main() {
    printf("%d (want -1)\n", f(1));
    return 0;
}
