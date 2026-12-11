/* val-078-setjmp-volatile.cy — plain C setjmp / longjmp.
 *
 *   a `volatile` local keeps its last stored value after a longjmp back into
 *   the function (C11 7.13.2.1).  It used to be a MIR register, so the
 *   longjmp restored the value it had at the setjmp.
 *
 *   two jmp_bufs set in one function: a longjmp to the first returns to the
 *   first setjmp.  The interpreter (-ei) kept one resume point per function,
 *   so a longjmp to the outer buffer resumed at the inner setjmp (a nested
 *   try whose inner catch didn't match never reached the outer one).
 *
 * Run: ./bin/classyc -I include cy-validate/val-078-setjmp-volatile.cy -eg
 *      (and -ei, -el: sketch/ei-exc/)
 * @expect: exit 0
 */
#include <stdio.h>
#include <setjmp.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

jmp_buf ja, jb, jc;
void jump(jmp_buf *j) { longjmp(*j, 1); }

/* No try in this function: a function with a try keeps every scalar in
   memory anyway, which would hide the volatile bug. */
void plain_c() {
    volatile int v = 0;
    if (setjmp(ja) == 0) { v = 5; jump(&ja); }
    check(v == 5, "a volatile local keeps the value stored before the longjmp");

    int trail = 0;
    if (setjmp(ja) == 0) {
        if (setjmp(jb) == 0) jump(&ja);
        else trail += 100;
    } else trail += 1;
    check(trail == 1, "longjmp to the outer of two buffers returns to the outer setjmp");

    volatile int depth = 0;
    if (setjmp(ja) == 0) {
        if (setjmp(jb) == 0) {
            if (setjmp(jc) == 0) jump(&jc);
            else { depth = 3; jump(&jb); }
        } else { depth = depth * 10 + 2; jump(&ja); }
    } else depth = depth * 10 + 1;
    check(depth == 321, "three nested buffers unwind one at a time");

    int n = 0;
    for (int i = 0; i < 1000; i++)
        if (setjmp(ja) == 0) jump(&ja); else n++;
    check(n == 1000, "one setjmp site reached 1000 times in a loop");
}

int main() {
    printf("=== setjmp / longjmp ===\n");
    plain_c();

    int outer = 0;
    try {
        try { throw new RuntimeException("inner"); }
        catch (NullException e) { outer = 100; }
    } catch (Exception e) { outer += 1; }
    check(outer == 1, "an unmatched inner catch passes the exception to the outer try");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
