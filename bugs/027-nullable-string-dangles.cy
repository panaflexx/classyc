/* bugs/027-nullable-string-dangles.cy
 *
 * A String? held its String without a reference of its own (a class value's
 * String field takes one), so it pointed into the scope arena: assigned in a
 * loop body, or in a try, it dangled once that scope was released.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (src/gen.c: the inline T? constructor and the (T?) cast
 * take a reference with c2m_str_own, like a String field store).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

void boom() { throw new Exception("boom"); }

int main() {
    String base = "b";
    String? o;
    for (int i = 0; i < 3; i++) o = base + i;
    check(o.HasValue && o.Value == "b2", "String? assigned in a loop");

    String? c;
    for (int i = 0; i < 3; i++) c = (String?) (base + i);
    check(c.HasValue && c.Value == "b2", "(String?) cast assigned in a loop");

    String? t;
    try { t = base + "!"; boom(); } catch (Exception e) { }
    check(t.HasValue && t.Value == "b!", "String? assigned in try");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
