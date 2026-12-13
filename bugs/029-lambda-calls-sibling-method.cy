/* bugs/029-lambda-calls-sibling-method.cy
 *
 * A lambda inside a method that calls another method of the same class by
 * bare name compiled with only "implicit declaration of function 'Add'" and
 * failed at run time with "can not load symbol Add".
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (src/check.c, lambda_qualify_members).  A lambda with a
 * Func<...> type captures `this` and calls this.Add, as below.  An `auto`
 * lambda is a plain function with no `this`: naming a method or field of
 * the class there is now a compile error that says to give it a Func type
 * (a field already was an error; a method silently became an external).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class Calc {
    int K;
    int Add(int a, int b) { return a + b + K; }
    int Apply(int a) { Func<int(int)> f = (int x) => Add(x, x); return f(a); }
};

int main() {
    Calc c;
    c.K = 1;
    check(c.Apply(3) == 7, "Func lambda calls a sibling method by bare name");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
