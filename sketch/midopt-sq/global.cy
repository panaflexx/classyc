#include <stdio.h>
int idx;
int arr[4];
void bump() { idx = 100; }
int main() {
    int caught = 0;
    idx = 0;
    bump();
    try { arr[idx] = 1; } catch (Exception e) { caught = 1; }
    printf("caught=%d (want 1)\n", caught);
    return 0;
}
