/* val-084-midopt-relational.cy — `i > j` bounds j by i's largest value.
 *
 * On the true side of `i > j` midopt lowered j's upper bound to
 * min(i) - 1 instead of max(i) - 1.  With i in [0,3] that claimed
 * j <= -1, so `j - 1` could "never be 0" and the division check went:
 * j == 1 divided by zero (SIGFPE) instead of throwing.
 *
 * Run: ./bin/classyc -I include cy-validate/val-084-midopt-relational.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int div_gt(void) {
    int caught = 0, s = 0;
    for (int i = 0; i <= 3; i++)
        for (int j = 0; j < 3; j++)
            if (i > j) {
                try { s += 100 / (j - 1); } catch (Exception e) { caught = 1; }
            }
    return caught;
}

int div_lt(void) {
    int caught = 0, s = 0;
    for (int i = 0; i <= 3; i++)
        for (int j = 0; j < 3; j++)
            if (j < i) {
                try { s += 100 / (j - 1); } catch (Exception e) { caught = 1; }
            }
    return caught;
}

/* What the refinement may still prove: j < i <= 3 keeps j in [0,2]. */
int keeps(void) {
    int a[3] = {0, 0, 0}, s = 0;
    for (int i = 0; i <= 3; i++)
        for (int j = 0; j < 3; j++)
            if (i > j) { a[j]++; s++; }
    return s == 6 && a[0] == 3 && a[1] == 2 && a[2] == 1;
}

int main() {
    printf("=== val-084: relational refinement ===\n");
    check(div_gt(), "i > j: j - 1 can be 0, the division check stays");
    check(div_lt(), "j < i: the same through the other operand order");
    check(keeps(), "j < i <= 3 still bounds j");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
