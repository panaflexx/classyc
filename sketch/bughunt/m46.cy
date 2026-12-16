#include <stdio.h>
class A { int S; };
class B : A { };
T Max1<T>(T x, T y) { return x > y ? x : y; }
T *Pk<T>(T *x, T *y) { return x.S >= y.S ? x : y; }
T *Pc<T : A>(T *x, T *y) { return x.S >= y.S ? x : y; }
int main() {
    A a; a.S = 1; A a2; a2.S = 2; B b; b.S = 5;
    printf("%d\n", Max1(3, 4));
    printf("%d\n", Pk(&a, &a2)->S);
    printf("%d\n", Pc(&a, &a2)->S);
    printf("%d\n", Pc(&a, (A *) &b)->S);
    printf("%d\n", Pk(&a, &b)->S);
    return 0;
}
