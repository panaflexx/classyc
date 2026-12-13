/* bugs/033-static-fields.cy
 *
 * A static field in a class is accepted by the parser but not supported:
 *   - Counter.Made from main fails in MIR generation ("undeclared reg N of
 *     func main");
 *   - `return Made;` in a static method reports "incompatible return-expr
 *     type in function returning an arithmetic value";
 *   - `int m = Made;` reports "incompatible types in assignment".
 * Static fields are not documented.  Either support them (one global per
 * field) or reject `static` on a field with a clear error.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.  OPEN.
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class Counter {
    static int Made;
    int Id;
    Counter() { Id = ++Made; }
    static int Total() { return Made; }
};

int main() {
    Counter a, b, c;
    check(Counter.Made == 3, "static field read from outside");
    check(Counter.Total() == 3, "static method returns the static field");
    check(c.Id == 3, "constructor increments the static field");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
