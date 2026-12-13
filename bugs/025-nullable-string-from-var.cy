/* bugs/025-nullable-string-from-var.cy
 *
 * Initializing or assigning a `String?` from a `String` *variable* fails in
 * MIR generation: "undeclared reg N of func main", at every -O level and
 * with -fno-midopt / -fno-ownership.  `int? y = x;` from an int variable
 * and `String? o = f();` from a call both work.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int main() {
    String s = "hi";
    String? o = s;
    check(o.HasValue && o.Value == "hi", "String? initialized from a String variable");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
