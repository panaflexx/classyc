/* Func<R(A...)> values, closures, bound methods and Event<void(...)>. */
#include <stdio.h>
#include "list.h"

typedef Func<long(long)> Fn;

long square(long x) { return x * x; }
Fn compose(Fn f, Fn g) { return x => g(f(x)); }       /* captures f and g by value */
Fn adder(long k) { return x => x + k; }

class Counter {
    int N;
    Event<void(int)> Changed;
    void Inc() { N++; Changed(N); }
};

class Log {
    String Prefix;
    void Write(int v) { printf("  %s%d\n", Prefix, v); }
};

int main() {
    Fn f = square;                                     /* a named function */
    Fn g = compose(adder(1), f);                       /* (x + 1)^2 */
    printf("g(4) = %ld, empty Func == 0: %d\n", g(4), (Fn) 0 == 0);

    /* captures are copies taken when the lambda is made */
    String who = "before";
    Func<String()> hello = () => "hi " + who;
    who = "after";
    printf("%s\n", hello());

    /* a List of Funcs */
    auto steps = List<Fn>();
    steps.Add(adder(10)); steps.Add(square); steps.Add(x => -x);
    long v = 2;
    for (Fn s in steps) v = s(v);
    printf("pipeline: %ld\n", v);

    /* Events: += subscribe (lambda, bound method), -= unsubscribe, fire by calling */
    Counter c;
    Log log; log.Prefix = "log: ";
    String tag = "seen ";
    Func<void(int)> printer = n => printf("  %s%d\n", tag, n);
    c.Changed += printer;
    c.Changed += log.Write;
    c.Inc();
    c.Changed -= printer;                              /* same function, same captures */
    c.Inc();
    printf("handlers left: %d\n", c.Changed.Count());

    /* calling an empty Func throws */
    Fn empty;
    try { empty(1); } catch (NullException e) { printf("empty: %s\n", e.ToString()); }
    return 0;
}
