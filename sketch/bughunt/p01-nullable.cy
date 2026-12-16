#include <stdio.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Box { int? Opt; String? Label; };
int calls = 0;
int? next(int v) { calls++; return v; }
int? none() { calls++; return null; }
int? pass(int? x) { return x; }
int main() {
    Box b;
    check(!b.Opt.HasValue, "nullable field starts null");
    b.Opt = 5;
    check(b.Opt.HasValue && b.Opt.Value == 5, "nullable field assign");
    b.Opt = null;
    check(!b.Opt.HasValue, "nullable field reset to null");
    calls = 0;
    int r = next(7) ?? 0;
    check(r == 7 && calls == 1, "?? evaluates left once");
    calls = 0;
    int r2 = none() ?? 3;
    check(r2 == 3 && calls == 1, "?? null left once");
    int? p = pass(9);
    check(p.HasValue && p.Value == 9, "nullable param/return");
    int? q = pass(null);
    check(!q.HasValue, "nullable null param");
    int? a = 3, c = 3;
    check(a == c, "nullable == nullable");
    int? e1; int? e2;
    check(e1 == e2, "null == null");
    check(a != e1, "value != null");
    String? s = "x";
    String t = s ?? "dflt";
    check(t == "x", "String? ?? keeps value");
    String? ns;
    String u = ns ?? "dflt";
    check(u == "dflt", "String? null ?? default");
    b.Label = "lbl";
    check(b.Label.HasValue && b.Label.Value == "lbl", "String? field");
    int? arr[3];
    arr[1] = 4;
    check(!arr[0].HasValue && arr[1].Value == 4, "array of int?");
    double? d = 2.5;
    check(f"{d}" == "2.5", f"double? in f-string: {d}");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
