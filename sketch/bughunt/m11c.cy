#include <stdio.h>
class Holder<Q> { Q Item; };
class P { int Q; int A() { return (Q) + 1; } int B() { return Q * 2; } };
int main() { P p; p.Q = 5; printf("%d %d\n", p.A(), p.B()); return 0; }
