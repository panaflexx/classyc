#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"
#include "set.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int main() {
    String u = "héllo wörld ✓";
    check(u.Length() == 13, f"code-point length ({u.Length()})");
    check(u.Substr(0, 5) == "héllo", "Substr over multibyte");
    check(u.Substr(12, 1) == "✓", "Substr last char");
    check(u.Substr(12, 50) == "✓", "Substr past end clamps");
    check(u.Upper() == "HÉLLO WÖRLD ✓", f"Upper non-ascii ({u.Upper()})");
    check("".Trim() == "", "Trim empty");
    check("   ".Trim() == "", "Trim spaces only");
    check("a".Replace("", "x") == "a", "Replace empty needle");
    check("aaa".Replace("a", "aa") == "aaaaaa", "Replace growing");
    check("abc".Find("") == 0, "Find empty");
    List<String> *p = ",a,,b,".Split(",");
    check(p.Count() == 5 && p[0] == "" && p[2] == "" && p[4] == "", f"Split keeps empties ({p.Count()})");
    delete p;
    List<String> *q = "".Split(",");
    check(q.Count() == 1 && q[0] == "", f"Split empty ({q.Count()})");
    delete q;
    String n = null;
    check(n.Length() == 0, "Length of null String");
    check(n + "x" == "x", "null + literal");
    String big = "";
    for (int i = 0; i < 10000; i++) big = big + "x";
    check(big.Length() == 10000, "10k concat");
    String ss = "ß"; String su = ss.Upper(); check(su == "SS" || su == "ß", f"sharp s upper: {su}");
    check("abc" < "abd", "String < compares text?");
    String x = "abc", y = (String) "ab" + "c";
    check(x == y && !(x != y), "== text");
    check(x.Equals(y), "Equals");
    String sx = "x", sv = "v";
    check((sx + 1 + 2) == "x12", "concat left to right");
    check((1 + 2 + sx) == "3x", "numbers add before concat");
    check((sv + 1.5) == "v1.5", "double concat");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
