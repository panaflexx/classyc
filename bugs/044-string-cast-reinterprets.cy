/* bugs/044-string-cast-reinterprets.cy
 *
 * A (String) cast of anything that isn't text compiles silently and
 * reinterprets the bits:
 *   (String) 42        -> the pointer 0x2a (SIGSEGV when printed)
 *   (String) 1.5       -> 0x1
 *   (String) &q        -> "" though Q has ToString() (`str + q` and f"{q}"
 *                         call it)
 *   (String) list_ptr  -> the List object's bytes read as text
 *   (String) &obj      -> likewise
 * `+` and f-strings already turn numbers and ToString() classes into text;
 * a cast should do the same, or be an error (then this file becomes a
 * cy-validate/diag test).  Found while probing: (String) "a,b".Split(",")
 * casts Split's List, since postfix binds tighter than the cast.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/check.c, N_CAST): a number, a ToString() class
 * (value or pointer) or a T? converts to its text, as (String) "" + x;
 * 0 / NULL stay the null String, text and void * are unchanged, and any
 * other pointer or class value is an error (cy-validate/diag/string-cast.cy).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class Q { int X; String ToString() { return f"Q{X}"; } };

int main() {
    int n = 42;
    double dv = 1.5;
    Q q;
    q.X = 7;
    String c = (String) n;
    String d = (String) dv;
    String b = (String) &q;
    check((void *) c != (void *) 42 && c == "42", "(String) int is its text");
    check((void *) d != (void *) 1 && d == "1.5", "(String) double is its text");
    check(b == "Q7", "(String) of a ToString() class calls it");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
