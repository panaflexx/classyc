#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
void boom() { throw new Exception("boom"); }
class V { String S; };
String g_s;
String grab(String a) { String r = a + "#"; boom(); return r; }
int main() {
    String base = "b";
    V v;
    try { v.S = base + "1"; boom(); } catch (Exception e) { }
    check(v.S == "b1", "value-class field assigned in try");
    String? o;
    try { o = base + "2"; boom(); } catch (Exception e) { }
    check(o.HasValue && o.Value == "b2", "String? assigned in try");
    auto l = List<String>();
    try { l.Add(base + "3"); boom(); } catch (Exception e) { }
    check(l.Count() == 1 && l[0] == "b3", "List.Add in try");
    try { g_s = base + "4"; boom(); } catch (Exception e) { }
    check(g_s == "b4", "global assigned in try");
    String r = "keep";
    try { r = grab(base); } catch (Exception e) { }
    check(r == "keep", "callee throws before assignment");
    String in_catch = "c";
    try { boom(); } catch (Exception e) { in_catch = in_catch + "!"; }
    check(in_catch == "c!", "assigned in catch");
    String nest = "n";
    try { try { nest = nest + "1"; boom(); } catch (Exception e) { nest = nest + "2"; boom(); } } catch (Exception e) { }
    check(nest == "n12", f"nested try ({nest})");
    String looped = "";
    for (int i = 0; i < 3; i++) { try { looped = looped + i; boom(); } catch (Exception e) { } }
    check(looped == "012", f"try in loop ({looped})");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
