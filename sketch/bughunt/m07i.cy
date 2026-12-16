#include <stdio.h>
void boom() { throw new Exception("boom"); }
int main() {
    int i = 1; long *p = 0; long z = 5;
    try { i = 2; p = &z; boom(); } catch (Exception e) { }
    printf("i=%d p=%d\n", i, p == &z);
    return 0;
}
