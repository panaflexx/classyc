/* Test 158: Generic methods inferring from class values, pointers, Strings */
#include <stdio.h>
class Pair { String A; String B; };
T First<T>(T a, T b) { return a; }
T *FirstPtr<T>(T *a, T *b) { return a; }
void Swap<T>(T *a, T *b) { T t = *a; *a = *b; *b = t; }
int main() {
    Pair x; x.A = "xa"; x.B = "xb";
    Pair y; y.A = "ya"; y.B = "yb";
    Pair z = First(x, y);
    Pair *zp = FirstPtr(&y, &x);
    String s1 = "one", s2 = "two";
    Swap(&s1, &s2);
    int i1 = 1, i2 = 2;
    Swap(&i1, &i2);
    Swap(&x, &y);
    printf("%s %s %s %s %d %s %s\n", z.A, zp.A, s1, s2, i1, x.A, y.B);
    return 0;
}
