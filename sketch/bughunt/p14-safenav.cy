#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Node { String Name; Node *Next; String Upper() { return Name + "!"; } int Len() { return Name.Length(); } };
enum Color { red, green, blue };
int main() {
    Node a; a.Name = "a"; Node b; b.Name = "bb"; a.Next = &b; b.Next = null;
    Node *pa = &a, *none = null;
    check((pa?.Next?.Name ?? "x") == "bb", "?. String field");
    check((none?.Name ?? "dflt") == "dflt", "?. on null with ??");
    check((pa?.Next?.Next?.Name ?? "end") == "end", "chain hits null");
    String u = pa?.Upper() ?? "n";
    check(u == "a!", "?. String method");
    String u2 = none?.Upper() ?? "n";
    check(u2 == "n", "?. String method on null");
    check(pa?.Next?.Len() == 2, "?. int method");
    check(none?.Len() == 0, "?. int on null is 0");
    Color c = blue;
    String cn = c.nameof(); check(cn == "blue", "enum nameof");
    String cs = f"{c}";
    check(cs == "blue" || cs == "2", f"enum in f-string gives {cs}");
    String s = null;
    check(s == null, "null String compare");
    String t = s ?? "z";
    check(t == "z", "null String ??");
    String em = ""; String co = em ?? "z";
    check(co == "", "empty string is not null");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
