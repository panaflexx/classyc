/* bugs/033-static-fields.cy
 *
 * A static field in a class is accepted by the parser but not supported:
 *   - Counter.Made from main fails in MIR generation ("undeclared reg N of
 *     func main");
 *   - `return Made;` in a static method reports "incompatible return-expr
 *     type in function returning an arithmetic value";
 *   - `int m = Made;` reports "incompatible types in assignment".
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (src/check.c, hoist_static_fields: each static field is
 * the global __sf_<Class>_<Field>, declared before the class's item; C.F,
 * Box<int>.F, obj.F and a bare F in the class's methods and lambdas name
 * it, and a base class's statics are found from a derived class).  A
 * static field can't hold a value of its own class (the class is
 * incomplete there): that is an error asking for a pointer.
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
