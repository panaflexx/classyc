/* oop-values.cy -- class values are values (fixes SHORTCOMINGS gotcha 10).
 *
 *   Copy:     P b = a;  b = a;            b gets its own Strings (deep copy)
 *   Destroy:  at scope exit a class value runs its destructor, then frees its
 *             String fields, then destroys its by-value class fields
 *   Move:     returning a local moves it; `move a` empties a
 *   Borrow:   passing by value doesn't copy; a callee that changes its
 *             parameter gets its own copy
 *   Temps:    a class value nobody keeps is destroyed at the end of the
 *             statement
 *
 * Leaks are measured with mallinfo2 (heap in use must not grow over 100000
 * rounds); a double free aborts in glibc.
 *
 * Run: ./bin/classyc -I include sketch/oop-values.cy -eg
 * Expect: ALL PASSED
 */
#include <stdio.h>
#include <string.h>
#include <malloc.h>
#include "list.h"

int fails = 0;
void check(int c, const char *what) { if (!c) { printf("FAIL %s\n", what); fails++; } }
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

int closed = 0;
class Handle { int Fd; ~Handle() { closed++; } };
class Person { String Name; int Age; };
class Team { Person Lead; String Title; };
class Device { Handle Port; List<int> Readings; String Name; };

Person make(int i) { Person p; p.Name = f"person{i}"; p.Age = i; return p; }
String name_of(Person p) { return p.Name; }
int rename_and_age(Person p) { p.Name = "changed"; return p.Age; }
Person keep;
void store(Person p) { keep = p; }

int main() {
    /* scope exit destroys fields, nested destructors run */
    { Device d; d.Readings.Add(1); d.Name = "dev"; }
    check(closed == 1, "Device's Handle field destroyed at scope exit");
    { Team t; t.Lead.Name = "ann"; t.Title = "lead"; }

    /* copies are independent */
    Person a; a.Name = "ann"; a.Age = 30;
    Person b = a;
    b.Name = "bob";
    check(strcmp(a.Name, "ann") == 0 && strcmp(b.Name, "bob") == 0, "copy-init is deep");
    Person c; c.Name = "old";
    c = a;
    a.Name = "zed";
    check(strcmp(c.Name, "ann") == 0, "assignment is deep");
    c = c;
    check(strcmp(c.Name, "ann") == 0, "self-assignment");
    Team t1; t1.Lead = a; t1.Title = "x";
    Team t2 = t1;
    t1.Lead.Name = "changed";
    check(strcmp(t2.Lead.Name, "zed") == 0, "nested class field copied deeply");

    /* returns move, borrowed params */
    Person m = make(7);
    check(strcmp(m.Name, "person7") == 0 && m.Age == 7, "returned local");
    check(strcmp(name_of(m), "person7") == 0, "borrowed parameter");
    check(rename_and_age(m) == 7 && strcmp(m.Name, "person7") == 0, "callee's change stays local");
    store(m);
    m.Name = "other";
    check(strcmp(keep.Name, "person7") == 0, "stored parameter is a copy");
    Person mv = move m;
    check(strcmp(mv.Name, "other") == 0 && m.Name == 0, "move empties the source");

    /* temporaries */
    check(strcmp(make(3).Name, "person3") == 0, "temporary's field");
    check(strcmp(name_of(make(4)), "person4") == 0, "temporary argument");

    /* no leaks, no double frees, over many rounds */
    long h0 = heap();
    for (int i = 0; i < 100000; i++) {
        Person p = make(i);
        Person q = p;
        q = make(i + 1);
        Team t; t.Lead = q; t.Title = p.Name;
        name_of(make(i));
        rename_and_age(p);
        Device d; d.Readings.Add(i);
    }
    long grew = heap() - h0;
    check(grew < 4096, "heap doesn't grow");
    printf("heap growth over 100000 rounds: %ld bytes\n", grew);

    if (fails == 0) printf("ALL PASSED\n");
    return fails;
}
