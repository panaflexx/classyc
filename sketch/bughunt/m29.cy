#include <stdio.h>
class Calc {
    int K;
    int Add(int a, int b) { return a + b + K; }
    int Apply(int a) { Func<int(int)> f = (int x) => Add(x, x); return f(a); }
};
int main() { Calc c; c.K = 1; printf("%d\n", c.Apply(3)); return 0; }
