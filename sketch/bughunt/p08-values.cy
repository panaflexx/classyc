#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class V { String S; int N; };
class Base { virtual String Who() { return "base"; } virtual ~Base() { } };
class D1 : Base { String Tag; D1() { Tag = "d1"; } override String Who() { return Tag; } };
interface Shape { double Area(); }
class Sq : Shape { double W; double Area() { return W * W; } };
V mk(String s) { V v; v.S = s; v.N = 1; return v; }
int main() {
    V a; a.S = "one"; a.N = 1;
    V b = a;
    b.S = b.S + "!";
    check(a.S == "one" && b.S == "one!", "value copy deep-copies String");
    V arr[3];
    for (int i = 0; i < 3; i++) arr[i] = mk(f"m{i}");
    check(arr[2].S == "m2", "array of values from function");
    V c = arr[1];
    arr[1].S = "x";
    check(c.S == "m1", "copy from array element");
    Base *p = new D1();
    check(p.Who() == "d1", "virtual via base");
    String w = f"{p.Who()}/{p.Who()}";
    check(w == "d1/d1", "virtual in f-string");
    delete p;
    Sq q; q.W = 3;
    Shape *sh = &q;
    check(sh.Area() == 9.0, "interface call");
    V swapA = mk("A"), swapB = mk("B");
    V tmp = swapA; swapA = swapB; swapB = tmp;
    check(swapA.S == "B" && swapB.S == "A", "swap values");
    a = a;
    check(a.S == "one", "self-assignment");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
