/* val-087-midopt-convert.cy — a range survives an assignment only if it
 * fits the variable's type.
 *
 * `signed char c = 200` stores -56 and `unsigned char u = 260` stores 4,
 * but midopt kept the right-hand side's range ([200,200], [260,260]) and
 * dropped the bounds checks it proved.  Each must throw.
 *
 * Run: ./bin/classyc -I include cy-validate/val-087-midopt-convert.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int big[256];
int arr[4];

int by_schar_init(void) {
    int caught = 0;
    signed char c = 200;                 /* -56 */
    try { big[c] = 1; } catch (Exception e) { caught = 1; }
    return caught;
}

int by_uchar_assign(void) {
    int caught = 0;
    unsigned char u;
    u = 260;                             /* 4 */
    try { arr[u - 257] = 1; } catch (Exception e) { caught = 1; }
    return caught;
}

int by_int_init(void) {
    int caught = 0;
    int i = 0xf0000000;                  /* negative */
    try { arr[i >> 30] = 1; } catch (Exception e) { caught = 1; }  /* -1, not 3 */
    return caught;
}

/* A range that fits still holds. */
int fits(void) {
    unsigned char u = 3;
    arr[u] = 5;
    return arr[3] == 5;
}

int main() {
    printf("=== val-087: ranges through conversions ===\n");
    check(by_schar_init(), "signed char c = 200 is negative");
    check(by_uchar_assign(), "unsigned char u = 260 is 4");
    check(by_int_init(), "int i = 0xf0000000 is negative");
    check(fits(), "a range that fits is kept");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
