/* bugs/028-generic-param-name-leak.cy
 *
 * A generic class's type parameters stayed registered as type names for the
 * rest of the file.  After #include "map.h" (class Map<K, V>), a method of a
 * class with fields K or V could not write f"{K}={V}" ("unary + or - operand
 * should be of an arithmetic type"), and (V) + 1 silently parsed as the cast
 * (V) (+1).
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (src/parser.c: unregister a generic class's parameter
 * names after its body, unless a generic function or method also uses the
 * name; those are registered file-wide by the pre-scan).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

#include "map.h"

class Holder<Q> { Q Item; };

class Pair {
    int K; int V; int Q;
    String Show() { return f"{K}={V}"; }
    int Paren() { return (Q) + 1; }
};

int main() {
    Pair p; p.K = 1; p.V = 2; p.Q = 5;
    check(p.Show() == "1=2", "f-string over fields named like map.h's K, V");
    check(p.Paren() == 6, "(Q) + 1 reads the field, not a cast");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
