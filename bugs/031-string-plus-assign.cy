/* bugs/031-string-plus-assign.cy
 *
 * `s += "x"` on a String variable is rejected ("invalid operand types of +"
 * and "incompatible types in assignment"), though s = s + "x" works and +=
 * on a String property works (it is rewritten to a set of get + value).
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (src/check.c: `s += x` on a String is rewritten to
 * `s = s + x`; a target with side effects, which would be evaluated twice,
 * is an error asking for a local).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int main() {
    String s = "a";
    s += "b";
    check(s == "ab", "String += literal");
    String t = "c";
    t += s;
    check(t == "cab", "String += String");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
