/* oop-4a-func.cy — OOP 4a: storable function values, Func<R(A...)>.
 * Named functions, function pointers, non-capturing lambdas (typed and
 * untyped), bound methods (virtual ones dispatch), null / empty Funcs, Funcs
 * as parameters, returns, fields, globals, list and map elements, casts, ?:,
 * and the NullException an empty call throws.
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-4a-func.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

typedef Func<int(int)> IntOp;

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

int add1(int x) { return x + 1; }
int sum3(int a, int b, int c) { return a + b + c; }
int seven() { return 7; }
String greet(String who) { return "hi " + who; }
int hits = 0;
void hit(int n) { hits += n; }

class Counter {
    int N;
    Counter(int n) { N = n; }
    int Add(int k) { N += k; return N; }
    virtual int Scale(int k) { return 2 * k; }
};
class Tripler : Counter {
    Tripler() : base(0) { }
    override int Scale(int k) { return 3 * k; }
};

class Button {
    String Label;
    Func<void(String)> OnClick;
    Button(String l) { Label = l; }
    void Click() { if (OnClick != 0) OnClick(Label); }
};
String last = "";
void record(String s) { last = s; }

IntOp global_op;

int apply(IntOp f, int v) { return f(v); }
IntOp pick(int which) { if (which) return add1; return x => x * 10; }
IntOp compose_twice(int which) { return which ? (IntOp) add1 : (IntOp) (x => x * 2); }
int fact(int n) { return n <= 1 ? 1 : n * fact(n - 1); }

int main() {
    IntOp f = add1;
    check(f(4) == 5 && f.Invoke(4) == 5, "named function, f(x) and f.Invoke(x)");
    f = (int x) => x * x;
    check(f(5) == 25, "typed lambda");
    f = x => x - 1;
    check(f(5) == 4, "untyped lambda takes types from the Func");
    int (*fp)(int) = add1;
    f = fp;
    check(f(1) == 2, "function pointer");
    check(apply(f, 9) == 10 && apply(x => x * 3, 9) == 27, "Func parameter, lambda argument");
    check(pick(1)(1) == 2 && pick(0)(2) == 20, "Func return values");
    check(compose_twice(1)(3) == 4 && compose_twice(0)(3) == 6, "casts and ?:");

    Func<int(int, int, int)> s3 = sum3;
    Func<int()> k = seven;
    Func<String(String)> g = greet;
    check(s3(1, 2, 3) == 6 && k() == 7 && strcmp(g("bob"), "hi bob") == 0,
          "three, zero parameters, String return");
    Func<void(int)> h = hit;
    h(2);
    h(3);
    check(hits == 5, "void return");

    Counter *c = new Counter(10);
    Func<int(int)> m = c.Add;
    m(5);
    check(c.N == 15, "bound method updates its object");
    Counter *t = new Tripler();
    IntOp sc = t.Scale;
    check(sc(7) == 21, "bound virtual method dispatches");
    Counter cv = Counter(1);
    IntOp mv = cv.Add;
    mv(1);
    check(cv.N == 2, "method bound to a value object");

    Func<void(int)> empty;
    IntOp z = 0;
    check(empty == 0 && z == 0 && f != 0 && 0 != f, "empty Funcs compare to 0");
    int caught = 0;
    try { empty(1); } catch (NullException e) { caught = strcmp(e.Message, "call of an empty Func") == 0; }
    check(caught, "calling an empty Func throws NullException");

    Button *b = new Button("OK");
    b.Click();
    check(strcmp(last, "") == 0, "unset field Func is empty");
    b.OnClick = record;
    b.Click();
    check(strcmp(last, "OK") == 0, "Func field");
    delete b;

    global_op = x => x + 100;
    check(global_op(1) == 101, "global Func");

    auto ops = List<IntOp>();
    ops.Add(add1);
    ops.Add(x => x * 2);
    ops.Add((int x) => x * 3);
    int total = 0;
    for (IntOp op in ops) total += op(10);
    check(total == 11 + 20 + 30, "List<Func>");

    auto table = Map<String, IntOp>();
    table["inc"] = add1;
    table["sq"] = x => x * x;
    check(table["inc"](1) == 2 && table["sq"](6) == 36, "Map<String, Func>");

    IntOp fr = fact;
    check(fr(5) == 120, "recursive function as a Func");

    printf(fails == 0 ? "ALL PASSED\n" : "%d FAILED\n", fails);
    return fails != 0;
}
