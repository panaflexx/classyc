/* val-085-midopt-arms.cy — only one arm of `?:` runs, `??`'s right side may
 * not run, and `({ ... })` holds statements.
 *
 * midopt walked both arms of `c ? a : b` in one state (so
 * `x < y ? x++ : y++` counted both increments), took `p ?? (k = 0, q)` as
 * always assigning k, and walked a statement expression as one straight
 * line (an `if` inside it always ran).  Each claimed a value the variable
 * did not have and dropped a bounds check: each must throw.
 *
 * Run: ./bin/classyc -I include cy-validate/val-085-midopt-arms.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

typedef struct N { int v; } N;
int arr[4];

int by_cond(void) {
    int x = 3, y = 2, caught = 0;
    (void) (x < y ? x++ : y++);          /* y++ only: x stays 3 */
    try { arr[x - 4] = 1; } catch (Exception e) { caught = 1; }
    return caught;
}

int by_coalesce(N *p) {
    N n = {1};
    int k = 9, caught = 0;
    N *q = p ?? (k = 0, &n);             /* p is set: k stays 9 */
    try { arr[k] = q->v; } catch (Exception e) { caught = 1; }
    return caught;
}

int by_stmtexpr(int b) {
    int caught = 0;
    try {
        ({ int t = 9; if (b) t = 0; arr[t] = 1; t; });   /* b == 0: t is 9 */
    } catch (Exception e) { caught = 1; }
    return caught;
}

/* What the arms may still prove: each arm sees its side of the test. */
int arm_facts(N *p) {
    return p != NULL ? p->v : -1;
}

int main() {
    N n = {7};
    printf("=== val-085: ?:, ?? and ({ }) ===\n");
    check(by_cond(), "?: runs one arm");
    check(by_coalesce(&n), "?? skips its right side when the left is set");
    check(by_stmtexpr(0), "an if inside ({ }) may not run");
    check(arm_facts(&n) == 7 && arm_facts(NULL) == -1, "arms see the condition");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
