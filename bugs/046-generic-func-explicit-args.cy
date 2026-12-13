/* bugs/046-generic-func-explicit-args.cy
 *
 * A generic function can't be called with explicit type arguments:
 * `Zero<int>()` and `Max<int>(3, 4)` are syntax errors ("syntax error on
 * int (expected '<statement>')", then "unfinished compound statement" for
 * the enclosing function).  Generic *methods* take them (Select<U>,
 * Calc.Pick<int>), and 10-generics documents only inference for functions.
 * So a function whose T appears only in its return type can't be given a
 * T at all: `Zero()` compiles without a diagnostic and picks one.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/parser.c primary_expr, src/check.c N_CALL): a
 * known generic function followed by `<types>(` parses its type arguments
 * into an N_TARGS child of the call, and check specializes from them
 * instead of inferring.
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

T Zero<T>() { T z = (T) 0; return z; }
T Max<T>(T a, T b) { return a > b ? a : b; }

int main() {
    check(Max<int>(3, 4) == 4, "explicit type argument with inferable parameters");
    check(Max<double>(1, 2.5) == 2.5, "explicit type argument converting an argument");
    check(Zero<int>() == 0 && Zero<double>() == 0.0, "T only in the return type");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
