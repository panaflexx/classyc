#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
String trace = "";
int f1() { int x = 1; defer trace += "a"; defer trace += "b"; return x + 1; }
int f2(int n) {
    for (int i = 0; i < n; i++) { defer trace += f"{i}"; if (i == 1) continue; if (i == 2) break; }
    return n;
}
String f3() { String s = "v"; defer trace += s; s += "w"; return s; }
int f4() { int x = 5; defer x = 99; return x; }
int f5() { try { defer trace += "t"; throw new RuntimeException("x"); } catch (e) { trace += "c"; } return 0; }
class Res { String N; Res(String n) { N = n; } ~Res() { trace += f"~{N}"; } };
int f6() { Res a = Res("a"); { Res b = Res("b"); defer trace += "d"; } return 1; }
int main() {
    trace = ""; f1(); check(trace == "ba", f"LIFO: {trace}");
    trace = ""; f2(5); check(trace == "012", f"loop defers with continue/break: {trace}");
    trace = ""; String r = f3(); check(r == "vw" && trace == "vw", f"defer sees later value: r={r} t={trace}");
    check(f4() == 5, "return value computed before defer");
    trace = ""; f5(); check(trace == "tc", f"defer runs on throw before catch: {trace}");
    trace = ""; f6(); check(trace == "d~b~a", f"defer vs destructors order: {trace}");
    int v = 0;
    switch (3) { case 1: v = 1; case 3: v += 3; case 4: v += 4; break; default: v = -1; }
    check(v == 7, "switch fallthrough");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
