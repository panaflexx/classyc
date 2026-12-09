/* Test 142: Borrowed parameters: read, method call, address, move */
#include <stdio.h>
class P { String Name; int Age; int Next() { return Age + 1; } void Bump() { Age++; } };
P mk(int i) { P p; p.Name = f"p{i}"; p.Age = i; return p; }
int readonly_len(P p) { return (int) p.Name.length(); }
int calls_method(P p) { p.Bump(); return p.Age; }
int takes_addr(P p) { P *q = &p; q->Age = 50; return p.Age; }
P gives_away(P p) { return move p; }
int main() {
    P a = mk(7);
    printf("%d %d %d\n", readonly_len(a), calls_method(a), takes_addr(a));
    P b = gives_away(a);
    printf("%s %d / %s %d\n", a.Name, a.Age, b.Name, b.Age);
    return 0;
}
