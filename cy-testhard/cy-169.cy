/* Test 169: Func types of Funcs, recursion through a captured holder */
#include <stdio.h>
class Holder { Func<int(int)> Fn; };
Func<int(int)> twice(Func<int(int)> f) { return (int x) => f(f(x)); }
int main() {
    Func<Func<int(int)>(Func<int(int)>)> tw = twice;
    Func<int(int)> inc = (int x) => x + 1;
    Func<int(int)> four = tw(tw(inc));
    Holder *h = new Holder();
    h.Fn = (int n) => n <= 1 ? 1 : n * h.Fn(n - 1);
    printf("%d %d\n", four(0), h.Fn(10));
    delete h;
    return 0;
}
