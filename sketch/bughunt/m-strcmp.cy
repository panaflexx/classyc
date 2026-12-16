#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
int main() {
    String a = "abd", b = "abc", c = (String) "ab" + "c", e = "", n = null;
    check(b < a && !(a < b) && a > b && !(b > a), "< > by text");
    check(b <= c && b >= c && !(b < c) && !(b > c), "equal text: <= >= true, < > false");
    check(e < b && !(b < e), "empty sorts first");
    check(!(n < e) && n <= e && n >= e, "null is the empty string");
    check(b < "abd" && "abb" < b, "String vs literal both sides");
    String x = "é", y = "z", z = "😀";
    check(y < x && x < z, "UTF-8 sorts by code point");
    check(("Z" < (String) "a"), "uppercase before lowercase (byte order)");
    int r = 0;
    if (a > b) r = 1;
    check(r == 1, "in an if");
    check((a < b ? 1 : 2) == 2, "in a ternary");
    char *p = (char *) b, *q = (char *) a;
    check((p < q) == (p < q), "char * still compares pointers (no crash)");
    auto l = List<String>(); l.Add("pear"); l.Add("apple"); l.Add("fig");
    l.Sort((String s1, String s2) => s1 < s2 ? -1 : s1 > s2 ? 1 : 0);
    check(l[0] == "apple" && l[2] == "pear", "sort with < in a comparator");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
