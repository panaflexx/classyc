/* bugs/029-lambda-calls-sibling-method.cy
 *
 * A lambda inside a method that calls another method of the same class by
 * bare name compiles with only "implicit declaration of function 'Add'" and
 * fails at run time with "can not load symbol Add".  It should call
 * this.Add (or be a compile-time error).  Generic and plain classes alike.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.  OPEN.
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class Calc {
    int Add(int a, int b) { return a + b; }
    int Apply(int a) { auto f = (int x) => Add(x, x); return f(a); }
};

int main() {
    Calc c;
    check(c.Apply(3) == 6, "lambda calls a sibling method by bare name");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
