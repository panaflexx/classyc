/* oop-4b-closures.cy — OOP 4b: capturing lambdas stored in Func values.
 * Captures are copies taken at creation: scalars, pointers, Strings (copied
 * into the environment), Funcs (their environments nested), `this` (also
 * implied by naming a member inside a method).  Lifetimes: a closure lives
 * in its function's String arena (freed at return or per loop iteration,
 * kept when returned); fields, globals, List / Map elements own a clone.
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-4b-closures.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

unsigned long c2m_str_checkpoint(void); /* the arena's allocation count */

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

typedef Func<int(int)> IntOp;

IntOp adder(int k) { return x => x + k; }
IntOp scaled(IntOp f, int s) { return x => f(x) * s; }
Func<String(String)> greeter(String greeting) {
    String punct = "!";
    return name => greeting + ", " + name + punct;
}

class Counter {
    int Total;
    String Name;
    IntOp OnStep;
    int Bump(int k) { Total += k; return Total; }
    IntOp Adder() { return x => Total += x; }
    IntOp Bumper(int scale) { return x => Bump(x * scale); }
    Func<String()> Describe() { String pre = "counter "; return () => pre + this.Name; }
    IntOp Shadow() { return Total => Total * 2; }
};

IntOp global_op;
void set_global(int k) { String s = "t"; s = s + "x"; global_op = x => x + k + (int) s.length(); }

void fill(List<IntOp> *ops, int n) {
    String tag = "ab";
    for (int i = 1; i <= n; i++) ops.Add(x => x * i + (int) tag.length());
}
void fill_map(Map<String, IntOp> *m) {
    String pre = "pre-";
    m["len"] = x => x + (int) pre.length();
    m["dbl"] = x => x * 2;
}
Counter *make_counter(String name, int step) {
    String label = name + "#";
    Counter *c = new Counter();
    c.Name = name;
    c.OnStep = x => x * step + (int) label.length();
    return c;
}

int main() {
    /* 1. captures */
    int base = 10;
    IntOp f = x => x + base;
    base = 99; /* the closure kept its copy */
    check(f(5) == 15, "int capture is a copy taken at creation");
    String who = "bob";
    Func<String(String)> g = s => s + " and " + who;
    check(strcmp(g("amy"), "amy and bob") == 0, "String capture");
    Counter *cp = new Counter();
    cp.Total = 3;
    IntOp viap = x => x + cp.Total;
    cp.Total = 4;
    check(viap(1) == 5, "class pointer capture sees the object, not a copy");
    Func<void(int)> v = x => cp.Total += x + base;
    v(1);
    check(cp.Total == 104, "void closure");

    /* 2. returned closures, Funcs capturing Funcs */
    IntOp a3 = adder(3), a7 = adder(7);
    check(a3(1) == 4 && a7(1) == 8, "closures returned from a function keep their captures");
    IntOp s = scaled(a3, 10);
    check(s(1) == 40, "a closure capturing a closure");
    IntOp chain = adder(0);
    for (int i = 0; i < 3; i++) chain = x => chain(x) + 1;
    check(chain(1) == 4, "each link captures the previous chain");
    Func<String(String)> hi = greeter("hello");
    check(strcmp(hi("ann"), "hello, ann!") == 0, "returned closure with String captures");

    /* 3. methods: this, implied members, shadowing */
    Counter *c = new Counter();
    c.Name = "main";
    IntOp add = c.Adder(), bump = c.Bumper(10), shadow = c.Shadow();
    add(5);
    bump(1);
    check(c.Total == 15, "methods: Total += x and Bump (x) mean this's");
    check(shadow(4) == 8, "a lambda parameter shadows the member");
    check(strcmp(c.Describe()(), "counter main") == 0, "explicit this capture");

    /* 4. owners take clones */
    Counter *mc = make_counter("mc", 3);
    check(mc.OnStep(2) == 6 + 3, "field set in a function whose arena is gone");
    set_global(40);
    check(global_op(2) == 44, "global set in a function");
    set_global(50);
    c.OnStep = global_op;
    set_global(60);
    check(c.OnStep(0) == 52 && global_op(0) == 62, "field copy is independent of the global");
    Counter *ic = new Counter() { .OnStep = x => x + base };
    check(ic.OnStep(1) == 100, "object initializer");

    auto ops = List<IntOp>();
    fill(&ops, 3);
    int t = 0;
    for (IntOp op in ops) t += op(10);
    check(t == 12 + 22 + 32, "List elements own their closures");
    ops.RemoveAt(0);
    check(ops.Count() == 2 && ops[0](1) == 4, "List.RemoveAt");
    auto m = Map<String, IntOp>();
    fill_map(&m);
    check(m["len"](1) == 5 && m["dbl"](3) == 6, "Map values own their closures");
    m["len"] = x => x - base;
    check(m["len"](100) == 1, "Map overwrite");

    /* 5. lifetimes: no growth from closures made and dropped */
    unsigned long before = c2m_str_checkpoint();
    int sum = 0;
    for (int i = 0; i < 1000; i++) {
        IntOp tmp = x => x + i;
        sum += tmp(0);
    }
    check(sum == 499500 && c2m_str_checkpoint() == before, "per-iteration closures are freed");
    IntOp last;
    for (int i = 0; i < 5; i++) last = x => x * 100 + i;
    check(last(1) == 104, "a closure assigned out of a loop survives it");

    delete cp; delete c; delete mc; delete ic;
    printf(fails == 0 ? "ALL PASSED\n" : "%d FAILED\n", fails);
    return fails != 0;
}
