#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
int main() {
    String u = "Schöne Grüße";
    check(u.Length() == 12, f"Length code points: {u.Length()}");
    check(u.Find("Grüße") == 7, f"Find code-point index: {u.Find(\"x\")}");
    check(u.Substr(7, 5) == "Grüße", f"Substr by code points: [{u.Substr(7, 5)}]");
    check(u.Substr(0, 100) == u, "Substr len past end clamps?");
    check(u.Replace("ü", "ue") == "Schöne Grueße", "Replace multibyte");
    String r = "aaa";
    check(r.Replace("a", "aa") == "aaaaaa", "Replace growing, no rescan");
    check(r.Replace("", "x") == "aaa", f"Replace empty old: [{r.Replace(\"\", \"x\")}]");
    check(r.Replace("a", "") == "", "Replace to empty");
    String t1 = "  \t x y \n "; check(t1.Trim() == "x y", "Trim whitespace");
    String t2 = "   "; check(t2.Trim() == "", "Trim all-space");
    String e = "";
    check(e.Trim() == "" && e.Length() == 0 && e.Empty(), "empty String methods");
    String n = null;
    check(n.Length() == 0, "null Length 0");
    String s1 = "a,,b,"; auto parts = s1.Split(",");
    check(parts.Count() == 4 && parts[1] == "" && parts[3] == "", f"Split keeps empties: {parts.Count()}");
    delete parts;
    String s2 = "abc"; auto p2 = s2.Split("");
    check(p2 != null, f"Split empty sep count {p2.Count()}");
    String s3 = "x--y--z"; auto p3 = s3.Split("--");
    check(p3.Count() == 3 && p3[2] == "z", "multi-char separator");
    check(p3.Join("+") == "x+y+z", "Join");
    check(u.Replace(7, 5, "Welt") == "Schöne Welt", f"Replace positional code points: [{u.Replace(7, 5, \"Welt\")}]");
    check(u.EndsWith("ße") && u.StartsWith("Sch") && u.Contains("ö"), "predicates multibyte");
    check(u.Upper().Lower() == "schöne grüße", "Upper/Lower chain");
    check(String.Copy("hello", 3) == "hel", "String.Copy");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
