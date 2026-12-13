/* bugs/030-property-incdec-value.cy
 *
 * A property ++/-- or assignment works as a statement, but its value can't
 * be used: `int a = c.V++;` reports "incompatible argument type for
 * arithmetic type parameter" and `(c.Auto = 4) + 1` reports "invalid
 * operand types of +".  The setter rewrite yields void.  C# gives the old
 * value for postfix and the new value for prefix and assignment.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (src/check.c, try_property_store: when the value is
 * used, the setter call is wrapped in ({ auto t = value; set (t); t; }),
 * with t the old value for postfix).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class C {
    int v;
    int V { get { return v; } set { v = value; } }
    int Auto { get; set; }
};

int main() {
    C c; c.V = 7;
    int old = c.V++;
    check(old == 7 && c.v == 8, "postfix ++ on a property yields the old value");
    int nw = ++c.V;
    check(nw == 9, "prefix ++ on a property yields the new value");
    int x = (c.Auto = 4) + 1;
    check(x == 5 && c.Auto == 4, "property assignment is an expression");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
