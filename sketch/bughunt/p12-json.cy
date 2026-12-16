#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Inner { int A; String S; };
class Outer { String Name; Inner In; List<int> *Nums; double D; bool B; };
class Esc { String S; };
int main() {
    Esc e; e.S = "q\"uote\\back\nline\ttab";
    String js = json(e);
    Esc e2 = (Esc) json(js);
    check(e2.S == e.S, f"round-trip escapes: {js}");
    Inner i; i.A = -5; i.S = "";
    Inner i2 = (Inner) json(json(i));
    check(i2.A == -5 && i2.S == "", "negative and empty string");
    Outer o; o.Name = "o"; o.In.A = 3; o.In.S = "in"; o.D = 2.5; o.B = true;
    o.Nums = new List<int>(); o.Nums.Add(1); o.Nums.Add(2);
    String oj = json(o);
    check(oj.Length() > 0, f"nested json: {oj}");
    Outer o2 = (Outer) json(oj);
    check(o2.In.A == 3 && o2.In.S == "in" && o2.D == 2.5 && o2.B, "nested round trip");
    check(o2.Nums != null && o2.Nums.Count() == 2, "List field round trip");
    Esc u; u.S = "héllo ✓";
    Esc u2 = (Esc) json(json(u));
    check(u2.S == u.S, f"utf-8 round trip: {json(u)}");
    int strict = 0;
    try { Inner bad = (Inner) json("{\"A\": 1}"); printf("%d\n", bad.A); } catch (KeyException ex) { strict = 1; }
    check(strict, "strict bind throws on a missing field");
    Inner len = (Inner)? json("{\"A\": 1}");
    check(len.A == 1, "lenient bind leaves a missing field");
    int threw = 0;
    try { Inner x = (Inner) json("{not json"); printf("%d\n", x.A); } catch (Exception ex) { threw = 1; }
    check(threw, "malformed json throws");
    dict d = { "a": 1, "n": null, "s": "x" };
    check("a" in d && "n" in d, "dict with null");
    delete o.Nums; delete o2.Nums;
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
