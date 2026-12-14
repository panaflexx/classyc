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
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-13 (src/preprocessor.c: fstring_expand_expr_macros runs macro
 * expansion on each `{expr}` slice in isolation before re-lexing; literal text
 * outside braces is untouched, and `#define F(x) f"{x}"` still does not
 * substitute macro parameter `x`).
 */
#include <stdio.h>
#include <stdatomic.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

#define SQ(x) ((x) * (x))
#define LIMIT 10

int main() {
    _Atomic int n = 42;
    check(f"{SQ(3)}" == "9", "function-like macro in f-string braces");
    check(f"{LIMIT}" == "10", "object-like macro in f-string braces");
    check(f"LIMIT={LIMIT:04d}" == "LIMIT=0010", "macro with format spec; literal text untouched");
    check(f"{atomic_load(&n)}" == "42", "standard atomic_load macro in f-string braces");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
