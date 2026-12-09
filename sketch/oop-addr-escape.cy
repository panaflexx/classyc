/* oop-addr-escape.cy -- a value whose address the program keeps isn't
 * moved at its last use (OOP 6b follow-up).
 *
 * Run: ./bin/classyc -I include sketch/oop-addr-escape.cy -eg
 * Expect: "own own" (before the fix: "shared shared": x and m were
 * moved, so the kept pointer and the bound method aliased the String now
 * owned by y / n, which y.Name = ... or the end of n's scope frees)
 */
#include <stdio.h>

class Person { String Name; int Age; long Buf() { return (long) (char *) Name; } };
Person make(int i) { Person p; p.Name = f"p{i}"; p.Age = i; return p; }

Person *kept;
void poke(Person *p) { kept = p; }

int main() {
    Person x = make(1);
    poke(&x);
    Person y = x;                    /* x's address is kept: a copy */
    printf("%s ", (char *) kept->Name == (char *) y.Name ? "shared" : "own");

    Person m = make(2);
    Func<long()> buf = m.Buf;        /* the Func keeps &m */
    Person n = m;                    /* a copy */
    printf("%s\n", buf() == n.Buf() ? "shared" : "own");
    return 0;
}
