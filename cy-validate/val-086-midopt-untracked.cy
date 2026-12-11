/* val-086-midopt-untracked.cy — globals, statics and volatiles carry no
 * midopt facts.
 *
 * Any call can change a global or a function's `static` (and so can a
 * store through any pointer); a longjmp back into a function brings a
 * volatile's latest value.  midopt kept `idx == 0` across `bump()`, and
 * the value from before `setjmp` in its second return, and dropped the
 * bounds check each time: each must throw.
 *
 * Run: ./bin/classyc -I include cy-validate/val-086-midopt-untracked.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>
#include <setjmp.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int arr[4];
int idx;
static int sidx;
jmp_buf jb;

void bump(void) { idx = 100; sidx = 100; }

int by_global(void) {
    int caught = 0;
    idx = 0;
    bump();
    try { arr[idx] = 1; } catch (Exception e) { caught = 1; }
    return caught;
}

int by_static(void) {
    int caught = 0;
    sidx = 0;
    bump();
    try { arr[sidx] = 1; } catch (Exception e) { caught = 1; }
    return caught;
}

int by_volatile(void) {
    volatile int k = 0;
    int caught = 0;
    if (setjmp(jb) == 0) {
        k = 50;
        longjmp(jb, 1);
    } else {
        try { arr[k] = 1; } catch (Exception e) { caught = 1; }
    }
    return caught;
}

int main() {
    printf("=== val-086: globals, statics, volatiles ===\n");
    check(by_global(), "a call may change a global");
    check(by_static(), "a call may change a static");
    check(by_volatile(), "a longjmp brings a volatile's latest value");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
