/* bugs/026-try-string-escape.cy
 *
 * A String built inside a try body and stored in a variable declared outside
 * it was freed when an exception reached the handler: the exception path
 * released the String arena back to the try's entry mark, so the variable
 * dangled (garbage text, use-after-free).  Nested trys and a try in a loop
 * were affected the same way.  String literals were not (they are static).
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (src/gen.c, N_TRY: skip the exception path's arena
 * release when the body assigns a String or tracked pointer declared outside
 * it, the rule the per-iteration loop scope already used).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

void boom() { throw new Exception("boom"); }
String make(String a) { return a + "!"; }

int main() {
    String s = "start";
    try { s = s + "x"; boom(); } catch (Exception e) { }
    check(s == "startx", "concat assigned in try, then throw");

    String m = "m";
    try { m = make(m); boom(); } catch (Exception e) { }
    check(m == "m!", "call result assigned in try");

    String n = "n";
    try { try { n = n + "1"; boom(); } catch (Exception e) { n = n + "2"; boom(); } }
    catch (Exception e) { }
    check(n == "n12", "nested try");

    String l = "";
    for (int i = 0; i < 3; i++) { try { l = l + i; boom(); } catch (Exception e) { } }
    check(l == "012", "try in a loop");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
