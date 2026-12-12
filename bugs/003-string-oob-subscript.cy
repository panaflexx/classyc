/* bugs/003-string-oob-subscript.cy
 *
 * Out-of-bounds substr on String (start beyond length).
 *
 * substr guarded a negative start or length (OutOfBoundsException) but
 * silently returned "" for a start past the end.  Now a start past the end
 * throws too.  A start equal to the length is the empty tail, and a length
 * that runs past the end is clamped, as in std::string::substr.  Positions
 * count code points.
 *
 * (This file used to call `Substr` / `Length`, which don't exist: the
 * String methods are lowercase.)
 *
 * Fixed 2026-12-11 (src/gen.c, SM_SUBSTR guard).
 */

#include <stdio.h>

int failed = 0;
void check(int cond, const char *label) {
    printf("  %s  %s\n", cond ? "PASS" : "FAIL", label);
    if (!cond) failed++;
}

int throws(String s, int pos, int len) {
    try { String r = s.substr(pos, len); return 0; }
    catch (OutOfBoundsException e) { return 1; }
}

int main() {
    String s = "héllo";                              /* length 5 (6 bytes) */
    check(throws(s, 10, 2), "start past the end throws");
    check(throws(s, 6, 1), "start = length + 1 throws");
    check(!throws(s, 5, 1) && s.substr(5, 1).length() == 0, "start = length gives \"\"");
    check(s.substr(3, 10).equals("lo"), "a long length is clamped");
    check(s.substr(1, 2).equals("él"), "positions count code points");
    check(throws(s, -1, 2), "negative start throws");
    check(throws(s, 1, -1), "negative length throws");
    String n = 0;
    check(!throws(n, 0, 1) && throws(n, 1, 1), "null String has length 0");
    return failed;
}
