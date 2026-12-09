/* Test 138: Class value returned through ?: and nested calls */
#include <stdio.h>
class P { String Name; int Age; };
P mk(const char *n, int a) { P p; p.Name = n; p.Age = a; return p; }
P older(P a, P b) { return a.Age > b.Age ? a : b; }
int main() {
    P x = mk("x", 3), y = mk("y", 9);
    P z = older(older(x, y), mk("w", 5));
    P q = (x.Age > 1) ? mk("t", 1) : mk("f", 2);
    printf("%s %d %s\n", z.Name, z.Age, q.Name);
    printf("%s\n", older(mk("a", 1), mk("b", 2)).Name);
    return 0;
}
