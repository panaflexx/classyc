#include <stdio.h>
class Calc { int Add(int a, int b) { return a + b; } int Apply(int a) { auto f = (int x) => Add(x, x); return f(a); } };
class GCalc<T> { T Add(T a, T b) { return a + b; } T Apply(T a) { auto f = (T x) => Add(x, x); return f(a); } };
int main() { Calc c; GCalc<int> g; printf("%d %d\n", c.Apply(3), g.Apply(4)); return 0; }
