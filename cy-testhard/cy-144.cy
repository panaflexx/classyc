/* Test 144: Defer and lambda capturing class value locals */
#include <stdio.h>
class P { String Name; };
int main() {
    P a; a.Name = "alpha";
    String n = a.Name;
    defer printf("deferred %s\n", n);
    Func<int()> f = () => (int) n.Length();
    P b = a;
    printf("%d %s %s\n", f(), b.Name, a.Name);
    return 0;
}
