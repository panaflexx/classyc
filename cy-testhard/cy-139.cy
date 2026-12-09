/* Test 139: Class values with goto, labels and try in the same function */
#include <stdio.h>
class P { String Name; };
P mk(int i) { P p; p.Name = f"p{i}"; return p; }
int main() {
    P a = mk(1);
    int n = 0;
top:
    { P b = a; n++; if (n < 3) goto top; printf("%s %d\n", b.Name, n); }
    try {
        P c = a;
        if (n == 3) throw new RuntimeException("boom");
        printf("not reached %s\n", c.Name);
    } catch (RuntimeException e) {
        printf("caught %s, a=%s\n", e.Message, a.Name);
    }
    P d = move a;
    printf("%s\n", d.Name);
    return 0;
}
