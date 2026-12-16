#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

interface Named { String Name(); }
class Tag<T> {
    T V;
    Tag(T v) { V = v; }
    String Name() { return f"tag:{V}"; }
    String ToString() { return f"<{V}>"; }
    int Twice() { return V * 2; }
    T Get() { return V; }
};
class Base { int V; virtual int Val() { return V; } virtual ~Base() { } };
class Kid<T> { T V; int Val() { return V + V; } };
class Calc<T> { T Add(T a, T b) { return a + b; } T Apply(T a) { auto f = (T x) => Add(x, x); return f(a); } };
void show(Ref<Named> n, String *out) { *out = n.Name(); }
int main() {
    Tag<int> t = Tag<int>(4);
    check(f"{t}" == "<4>", "ToString used only via f-string");
    String s = "x" + t;
    check(s == "x<4>", "ToString used only via concat");
    String nm;
    show(&t, &nm);
    check(nm == "tag:4", "method used only via Ref<I> interface view");
    Kid<int> *k = new Kid<int>(); k.V = 5;
    check(k.Val() == 10, "Kid.Val");
    delete k;
    Calc<int> c;
    check(c.Apply(3) == 6, "method used only from a lambda in another method");
    auto lst = List<Tag<int>>();
    lst.Add(Tag<int>(1)); lst.Add(Tag<int>(2));
    auto names = lst.Select<String>((Tag<int> x) => x.Name());
    check(names[1] == "tag:2", "method used only inside a lambda");
    Tag<String> ts = Tag<String>("s");
    check(ts.Get() == "s", "Tag<String> without Twice");
    auto m = Map<String, Tag<int>>();
    m["a"] = Tag<int>(9);
    check(m["a"].Twice() == 18, "method via Map element");
    auto tl = List<Tag<int>>(); tl.Add(Tag<int>(7));
    check(tl.ToJson().Length() > 0, f"ToJson on List of generic class: {tl.ToJson()}");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
