/* oop-moves-errors.cy -- a class value can't be used after `move` took its
 * value, until it is assigned again (OOP 6b).
 *
 * (A List / Map / Set is the exception: once moved from it is a valid
 * empty collection.)
 *
 * Run: ./bin/classyc -I include sketch/oop-moves-errors.cy -eg
 * Expect: 5 errors, on lines 26, 30, 35, 43 and 52; nothing else
 */
#include <stdio.h>
#include "list.h"

class Person { String Name; int Age; };
void show(Person p) { printf("%s\n", p.Name); }

int main(int argc, char **argv) {
    Person a; a.Name = "ann";
    Person b; b.Name = "bob";
    Person c; c.Name = "cy";
    Person d; d.Name = "di";
    Person e; e.Name = "ed";
    Person f; f.Name = "fi";
    List<int> xs; xs.Add(1);

    Person a2 = move a;
    show(a);                              /* moved */
    a = a2;                               /* fine again */
    show(a);
    if (argc > 1) { Person b2 = move b; }
    show(b);                              /* moved on one path */
    for (int i = 0; i < 2; i++) {
        show(c);                          /* fine */
    }
    for (int i = 0; i < 2; i++) {
        Person d2 = move d;               /* moved again on the next pass */
        show(d);
    }
    while (argc > 5) {
        Person e2 = move e;               /* fine: the loop ends here */
        break;
    }
    for (int i = 0; i < 2; i++) {
        Person f2 = move f;               /* f.Age below does not give f a value */
        f.Age = 1;
    }
    List<int> ys = move xs;
    printf("%d\n", xs.Count());           /* fine: a moved-from List is empty */
    switch (argc) {
    case 3: { Person g = move c; break; }
    default: break;
    }
    show(c);                              /* moved in one case */
    return 0;
}
