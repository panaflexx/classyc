/* Test 135: Deeply nested class values copied and moved */
#include <stdio.h>
class Inner { String A; String B; };
class Mid { Inner X; Inner Y; String Tag; };
class Outer { Mid M1; Mid M2; int N; };
Outer build(int i) {
    Outer o;
    o.M1.X.A = f"a{i}"; o.M1.X.B = f"b{i}"; o.M1.Y.A = f"c{i}";
    o.M2.Tag = f"t{i}"; o.N = i;
    return o;
}
int main() {
    Outer a = build(1);
    Outer b = a;
    b.M1.X.A = "changed";
    Outer c = move b;
    printf("%s %s %s %d\n", a.M1.X.A, c.M1.X.A, c.M2.Tag, c.N);
    for (int i = 0; i < 1000; i++) { Outer t = build(i); Outer u = t; a = u; }
    printf("%s %d\n", a.M2.Tag, a.N);
    return 0;
}
