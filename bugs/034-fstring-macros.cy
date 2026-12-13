/* bugs/034-fstring-macros.cy
 *
 * Macros are not expanded inside f-string braces.  An f-string is a single
 * string token when the preprocessor runs, and its {expressions} are lexed
 * later, so f"{SQ(3)}" reports "implicit declaration of function 'SQ'" and
 * f"{LIMIT}" reports "undeclared identifier LIMIT".  This also breaks
 * standard macros that look like functions: f"{atomic_load(&n)}" compiles
 * with a warning and fails at run time ("can not load symbol atomic_load").
 * Workaround: compute the value into a local first.
 *
 * Status: NOFIX / WONTFIX (2026-12-13).  By design, C preprocessing runs
 * before f-string interpolation braces are lexed, so macros inside f"..."
 * literals are not expanded.  Bind macro expressions to a local before
 * interpolating them.  Found 2026-12-12.
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

#define SQ(x) ((x) * (x))
#define LIMIT 10

int main() {
    check(f"{SQ(3)}" == "9", "function-like macro in f-string braces");
    check(f"{LIMIT}" == "10", "object-like macro in f-string braces");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
