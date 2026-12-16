#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int ctor_n = 0, dtor_n = 0;
class R { int Id; R() { ctor_n++; } ~R() { dtor_n++; } };
class Holder { R A; R B; };
int boom(int x) { if (x) throw new Exception("boom"); return 1; }
class W { int V; W(int v) { boom(v == 3); V = v; } };
int main() {
    ctor_n = 0; dtor_n = 0;
    try {
        auto h = Holder { .A = R(), .B = R() };
        boom(1);
    } catch (Exception e) { }
    check(ctor_n == dtor_n, f"members destroyed on throw (ctor={ctor_n} dtor={dtor_n})");
    int caught = 0;
    try { W *w = new W(3); delete w; } catch (Exception e) { caught = 1; }
    check(caught, "throwing ctor caught");
    String s = "start";
    try { s = s + "x"; boom(1); s = "never"; } catch (Exception e) { s = s + "y"; }
    check(s == "startxy", f"String state after throw: {s}");
    int fin = 0;
    for (int i = 0; i < 3; i++) {
        try { if (i == 1) continue; boom(i == 2); } catch (Exception e) { fin += 10; } finally { fin++; }
    }
    check(fin == 13, f"finally with continue ({fin})");
    int depth = 0;
    try {
        try { boom(1); } catch (Exception e) { depth = 1; throw new Exception("again"); }
    } catch (Exception e2) { depth++; }
    check(depth == 2, "rethrow from catch");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
