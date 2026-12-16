#include <stdio.h>
#include <string.h>
#include <math.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
class Inner { int A; String S; };
class Rec { String Name; double V; long Big; bool On; Inner In; List<int> *Nums; };
int main() {
    Rec r; r.Name = "q\"uo\\te\n\ttab/é😀\x01"; r.V = 0.1; r.Big = 9007199254740993; r.On = true;
    r.In.A = -5; r.In.S = ""; r.Nums = new List<int>(); r.Nums.Add(1); r.Nums.Add(-2);
    String js = json(r);
    printf("%s\n", js);
    Rec b = (Rec) json(js);
    check(b.Name == r.Name, f"string escapes round trip: [{b.Name}]");
    check(b.V == 0.1, f"double round trip {b.V}");
    check(b.Big == 9007199254740993, f"long > 2^53 round trip {b.Big}");
    check(b.On && b.In.A == -5 && b.In.S == "", "bool, nested, empty string");
    check(b.Nums != null && b.Nums.Count() == 2 && b.Nums[1] == -2, "list field");
    dict d = json("{\"u\": \"\\u00e9\\ud83d\\ude00\", \"n\": -1.5e3, \"z\": null, \"a\": [], \"o\": {}}");
    check(strcmp((char *) d.u, "é😀") == 0, f"\\u escapes incl. surrogate pair: [{(char *) d.u}]");
    check((double) d.n == -1500.0, "exponent number");
    check(json(d.a) == "[]" && json(d.o) == "{}", f"empty containers: {json(d.a)} {json(d.o)}");
    dict bad = json("{\"x\": 1,");
    check(1, "truncated JSON didn't crash");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
