#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
int? half(int x) { if (x % 2) return null; return x / 2; }
String? name(int i) { if (i < 0) return null; return f"n{i}"; }
int main() {
    int? a = 3, b = null;
    check(a.HasValue && !b.HasValue, "HasValue");
    check((a ?? 9) == 3 && (b ?? 9) == 9, "?? on int?");
    check(half(4).HasValue && half(4).Value == 2 && !half(3).HasValue, "int? return");
    String s = name(-1) ?? "none";
    check(s == "none", "?? on String? null");
    String t = name(5) ?? "none";
    check(t == "n5", "?? on String? value");
    for (int i = 0; i < 300; i++) { String? q = name(i); if (q.Value != f"n{i}") { check(0, "loop"); break; } }
    check(1, "String? in a loop");
    int? c = a;
    c = null;
    check(a.HasValue && a.Value == 3 && !c.HasValue, "assign null independent copy");
    List<int?> li = List<int?>(); li.Add(1); li.Add(null); li.Add(3);
    int cnt = 0; for (int? v in li) if (v.HasValue) cnt++;
    check(cnt == 2, "List<int?>");
    String n = null;
    String m = n ?? "dflt";
    check(m == "dflt", "?? on plain null String");
    check(f"{b}" == "null" && f"{a}" == "3", f"format nullable: {b} {a}");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
