#include <stdio.h>
typedef struct N { int v; } N;
int cont(int n) {               /* continue carries p = NULL to the next iteration */
    N a = {1};
    N *p = &a;
    int s = 0;
    for (int i = 0; i < n; i++) {
        if (i == 1) { p = NULL; continue; }
        s += p->v;              /* i == 2: p is NULL */
    }
    return s;
}
int brk(int n) {                /* break leaves with p = NULL */
    N a = {1};
    N *p = &a;
    for (int i = 0; i < n; i++) {
        p = NULL;
        if (i == 0) break;
        p = &a;
    }
    return p->v;                /* NULL */
}
int wcont(int n) {              /* while + continue, step before the continue */
    N a = {1};
    N *p = &a;
    int i = 0, s = 0;
    while (i < n) {
        i++;
        if (i == 2) { p = NULL; continue; }
        s += p->v;              /* i == 3: NULL */
    }
    return s;
}
int sw_cont(int n) {            /* continue inside a switch belongs to the loop */
    N a = {1};
    N *p = &a;
    int s = 0;
    for (int i = 0; i < n; i++) {
        switch (i) {
        case 1: p = NULL; continue;
        default: break;
        }
        s += p->v;              /* i == 2: NULL */
    }
    return s;
}
int main() {
    int caught = 0;
    try { cont(3); } catch (Exception e) { caught += 1; }
    try { brk(3); } catch (Exception e) { caught += 10; }
    try { wcont(4); } catch (Exception e) { caught += 100; }
    try { sw_cont(3); } catch (Exception e) { caught += 1000; }
    printf("caught=%d (want 1111)\n", caught);
    return 0;
}
