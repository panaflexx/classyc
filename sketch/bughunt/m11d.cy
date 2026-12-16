#include <stdio.h>
typedef int Q;
class P { int Q; int A() { return (Q) + 1; } };
int main() { P p; p.Q = 5; printf("%d\n", p.A()); return 0; }
