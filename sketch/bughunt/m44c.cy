#include <stdio.h>
#include <stddef.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
enum Color { red, green };
class Q { int X; String ToString() { return f"Q{X}"; } int Twice() { return 2 * X; } };
int calls = 0;
int bump() { return ++calls; }
int main() {
    String z = (String) 0, nl = (String) NULL;
    check(z == null && nl == null, "(String) 0 / NULL stay null");
    String src = "abc"; void *vp = (void *) src;
    check((String) vp == "abc", "(String) void * keeps the pointer");
    char ch = 'A';
    String cs = (String) ch;
    check(cs == f"{ch}", f"char: [{cs}] vs f-string [{ch}]");
    Color c = green; bool b = true; long big = -9000000000; unsigned u = 7;
    check((String) c == f"{c}" && (String) b == f"{b}", f"enum [{(String) c}] bool [{(String) b}]");
    check((String) big == "-9000000000" && (String) u == "7", "long, unsigned");
    int? ni = 5, nn = null;
    check((String) ni == "5" && (String) nn == "null", f"nullable [{(String) ni}] [{(String) nn}]");
    Q q; q.X = 4;
    check((String) q.Twice() == "8" && (String) q == "Q4", "call operand, class value");
    String once = (String) bump();
    check(once == "1" && calls == 1, "operand evaluated once");
    String sum = (String) (1 + 2) + "x";
    check(sum == "3x", "cast then concat");
    char *cp = "raw";
    check((String) cp == "raw" && (String) "lit" == "lit", "text unchanged");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
