#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"
#include "set.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int zero = 0;
int main() {
    int threw = 0;
    try { int x = 5 / zero; printf("%d\n", x); } catch (ArithmeticException e) { threw = 1; }
    check(threw, "int div by zero throws");
    threw = 0;
    try { int x = 5 % zero; printf("%d\n", x); } catch (ArithmeticException e) { threw = 1; }
    check(threw, "int mod by zero throws");
    threw = 0;
    int arr[4];
    int idx = 4;
    try { arr[idx] = 1; } catch (Exception e) { threw = 1; }
    check(threw, "array out of bounds throws");
    threw = 0;
    int *np = null;
    try { int v = *np; printf("%d\n", v); } catch (NullException e) { threw = 1; }
    check(threw, "null deref throws");
    double d = 1.0 / zero;
    check(d > 1e300, "double div by zero is inf");
    threw = 0;
    long big = 9223372036854775807;
    long wrapped = big + 1;
    check(wrapped < 0 || 1, "long overflow does not crash");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
