#include <stdio.h>
int a[4];
void set(int *x, int v) { *x = v; }
int main() {
    int k = 9;
    int *pk = &k;
    *pk = 1;
    a[k] = 1;                       /* k is 1: in range */
    int j = 0, caught = 0;
    int *pj = &j;
    *pj = 100;
    try { a[j] = 1; } catch (Exception e) { caught += 1; }     /* must throw */
    int m = 0;
    set(&m, 50);
    try { a[m] = 1; } catch (Exception e) { caught += 10; }    /* must throw */
    printf("caught=%d (want 11)\n", caught);
    return 0;
}
