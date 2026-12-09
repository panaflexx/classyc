/* oop-wcopy.cy -- -Wcopy reports each deep copy of a class value the
 * compiler couldn't turn into a move (OOP 6c), one message per reason.
 *
 * Run: ./bin/classyc -Wcopy -I include sketch/oop-wcopy.cy -eg
 * Expect: 12 warnings, on lines 25 (global), 34 (used again),
 * 37 (used again), 39 (field), 47 (for-in variable), 51 (static),
 * 52 (literal), 61 (address taken), 69 (goto), and the parameters on
 * lines 74 (assigned), 78 (method call) and 82 (moved); then
 * "p1 p1 p1 1 2 p3 4 9"
 * (and no warnings at all without -Wcopy)
 */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

class Person {
    String Name; int Age;
    int Older() { return Age + 1; }
};
class Team { Person Lead; String Title; Func<int(int)> Score; };

Person boss;
Person make(int i) { Person p; p.Name = f"p{i}"; p.Age = i; return p; }
Person get_boss() { return boss; }        /* a global */

int addr_taken();
int with_goto(int n);

int main() {
    Person a = make(1);
    Person moved = a;                     /* a never used again: a move, no warning */
    Person b = make(1);
    Person c = b;                         /* b is used again below */
    printf("%s ", b.Name);
    Team t; t.Lead = c; t.Title = "x";    /* c never used again: a move */
    Team u = t;                           /* t is used again below */
    printf("%s ", t.Lead.Name);
    Person d = t.Lead;                    /* a field */
    boss = d;                             /* d never used again: a move */
    Person e = get_boss();                /* a call result: no copy here */
    printf("%s ", e.Name);

    auto crew = List<Person>();
    crew.Add(make(2));
    auto byname = Map<String, Person>();
    for (auto p in crew) byname[p.Name] = p;   /* a for-in variable */
    printf("%d ", (int) byname.Count());

    static Person keep;
    Person k = keep;                      /* a static */
    Person lit = (Person) { f"p{3}", 3 }; /* a literal */
    printf("%d %s %d %d\n", (int) crew.Count() + 1, lit.Name, addr_taken(), with_goto(9));
    return 0;
}

Person *seen;
int addr_taken() {
    Person x = make(3);
    seen = &x; seen->Age++; seen = NULL;
    Person y = x;                         /* x's address is taken */
    return y.Age;
}

int with_goto(int n) {
    Person x = make(n);
again:
    if (n-- > 0) goto again;
    Person y = x;                         /* goto: no last-use analysis */
    return y.Age;
}

void relabel(Person p) {
    p.Name = "changed";                   /* assigned: copied on entry */
}

int ask(Person p) {
    return p.Older();                     /* a method call: copied on entry */
}

Person hand_over(Person p) {
    return move p;                        /* moved: copied on entry */
}

