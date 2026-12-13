/* A method named without its () is a code address, not a value: as an
   operand it is an error.  As a Func it is a bound method, and a
   function-pointer field is ordinary C. */
#include <stdio.h>
#include "list.h"

class C {
    int K;
    int N() { return 3; }
    int Twice(int x) { return 2 * x; }
    int Use() {
        Func<int(int)> f = (int x) => Twice(x);       /* Func lambda: captures this */
        auto g = (int x) => Twice(x);                  /* WARN */
        return f(1) + g(1);
    }
};
struct S { int (*cb)(int); };
int one(int x) { return x; }

int main() {
    C c;
    struct S s;
    s.cb = one;
    auto l = List<int>();
    l.Add(1);
    Func<int()> bound = c.N;                           /* a bound method */
    int ok = c.N() + l.Count() + bound() + (s.cb != NULL) + (s.cb == one);
    int a = l.Count != 3;                              /* WARN */
    int b = c.N == 3;                                  /* WARN */
    int d = c.N + 1;                                   /* WARN */
    if (!c.N) ok++;                                    /* WARN */
    if (ok > 0 && c.N) ok++;                           /* WARN */
    printf("%d %d %d %d\n", ok, a, b, d);
    return 0;
}
