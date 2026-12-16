#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

interface Labeled { String Label(); }
class A { String N; A(String n) { N = n; } String Label() { return "A:" + N; } };
class B impl Labeled { int K; B(int k) { K = k; } String Label() { return f"B{K}"; } };
String show(Ref<Labeled> r) { return r.Label(); }
int main() {
    A a = A("x");
    B b = B(7);
    check(show(&a) == "A:x" && show(&b) == "B7", "Ref<I> over two classes");
    auto hs = List<Any<Labeled>*>();
    hs.Owns();
    for (int i = 0; i < 5; i++) hs.Add(any<Labeled>(new A(f"n{i}")));
    hs.Add(any<Labeled>(new B(9)));
    String all = "";
    for (Any<Labeled> *h in hs) all = all + h.Label() + ",";
    check(all == "A:n0,A:n1,A:n2,A:n3,A:n4,B9,", f"List of Any<I> ({all})");
    auto refs = List<Ref<Labeled>>();
    refs.Add(&a); refs.Add(&b);
    a.N = "changed";
    check(refs[0].Label() == "A:changed", "Ref is a view, not a copy");
    Any<Labeled> *one = any<Labeled>(new A("solo"));
    String got = show(one);
    delete one;
    check(got == "A:solo", "String from Any outlives the handle");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
