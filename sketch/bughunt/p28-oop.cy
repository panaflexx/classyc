#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
String log = "";
class A {
    String Name;
    A(String n) { Name = n; log += f"A({n})"; }
    virtual String Who() { return "A"; }
    virtual String Chain() { return "a"; }
    virtual int Score { get { return 1; } }
    virtual ~A() { log += f"~A({Name})"; }
};
class B : A {
    B(String n) : base(n + "b") { log += "B"; }
    override String Who() { return "B"; }
    override String Chain() { return base.Chain() + "b"; }
    override int Score { get { return base.Score + 10; } }
    ~B() { log += "~B"; }
};
class C : B {
    C() : base("c") { log += "C"; }
    override String Who() { return "C:" + base.Who(); }
    override String Chain() { return base.Chain() + "c"; }
    override int Score { get { return base.Score + 100; } }
    ~C() { log += "~C"; }
};
interface Named { String Who(); }
String callWho(Ref<Named> n) { return n.Who(); }
T *Pick<T : A>(T *x, T *y) { return x.Score >= y.Score ? x : y; }
int main() {
    log = "";
    A *p = new C();
    check(log == "A(cb)BC", f"ctor order: {log}");
    check(p.Who() == "C:B" && p.Chain() == "abc" && p.Score == 111, f"virtual/base chain: {p.Who()} {p.Chain()} {p.Score}");
    check(p.Name == "cb", "base ctor arg");
    log = ""; delete p;
    check(log == "~C~B~A(cb)", f"dtor order through base ptr: {log}");
    B b = B("x");
    C c;
    check(callWho(&b) == "B" && callWho(&c) == "C:B", "Ref<I> dispatch");
    check(Pick((A *) &b, (A *) &c) == (A *) &c, "generic constraint uses virtual property");
    auto lst = List<A *>(); lst.Add(new A("1")); lst.Add(new B("2")); lst.Add(new C());
    String all = ""; for (A *x in lst) all += x.Who() + ",";
    check(all == "A,B,C:B,", f"list of base ptrs: {all}");
    for (A *x in lst) delete x;
    A *pb = &b;
    check(pb.Who() == "B", "value object through base pointer");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
