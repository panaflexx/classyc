#include <stdio.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Inner { int A; int B; };
class Outer { Inner In; int N; String S; };
class Base { int X; };
class Derived : Base { int Y; };
int log_n = 0; int order[8];
int mark(int v) { order[log_n++] = v; return v; }
class Counter {
    int setn;
    int val;
    int Val { get { return val; } set { setn++; val = value; } }
};
Inner make(int a) { return Inner { .A = a, .B = a * 2 }; }
int sumin(Inner i) { return i.A + i.B; }
int main() {
    auto o = Outer { .N = 1, .S = "s" };
    check(o.N == 1 && o.S == "s", "basic init");
    auto o2 = Outer { .In = Inner { .A = 2, .B = 3 }, .N = 4 };
    check(o2.In.A == 2 && o2.In.B == 3 && o2.N == 4, "nested init");
    auto d = Derived { .X = 5, .Y = 6 };
    check(d.X == 5 && d.Y == 6, "inherited field init");
    log_n = 0;
    auto i3 = Inner { .B = mark(2), .A = mark(1) };
    check(order[0] == 2 && order[1] == 1 && i3.A == 1, "init order is source order");
    auto c = Counter { .Val = 3 };
    check(c.Val == 3 && c.setn == 1, "property setter in init");
    check(make(4).B == 8, "init in return");
    check(sumin(Inner { .A = 1, .B = 2 }) == 3, "init as argument");
    Inner arr[2];
    arr[1] = Inner { .A = 9 };
    check(arr[1].A == 9 && arr[1].B == 0, "init into array element, rest zero");
    Derived *pd = new Derived { .Y = 7 };
    check(pd->Y == 7 && pd->X == 0, "new with init");
    delete pd;
    String big = "abc";
    for (int k = 0; k < 3; k++) { auto t = Outer { .S = big + k }; if (k == 2) check(t.S == "abc2", "init with String temp in loop"); }
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
