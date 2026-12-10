/* val-073-value-semantics.cy — class values are values (gotcha 10).
 *
 *   P b = a;  b = a;      deep copy: b gets its own Strings, Func
 *                         environments and class fields
 *   scope exit            destructor, then String / Func / Event fields,
 *                         then by-value class fields
 *   return local          moves it; returning a field or global copies it
 *   f (p)                 borrows p; a callee that changes p (or calls a
 *                         method on it) works on its own copy
 *   move-only             a class with a destructor, a List / Map / Set or an
 *                         Event (or such a field) is handed over with `move`;
 *                         the callee owns a move-only parameter
 *   temporaries           `f ().Name`, `g (f ())`: destroyed at the end of
 *                         the statement
 *   List<P>               Add copies, the list frees its elements' Strings
 *
 * Before: copies shared Strings (a change through one showed in the other,
 * and freeing one freed both), stack values leaked their Strings, and a
 * destructor didn't run for a value initialized from a call.
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-073-value-semantics.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include <malloc.h>
#include "list.h"
#include "map.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

int closed = 0;
class Handle { int Fd; Handle(int fd) { Fd = fd; } ~Handle() { if (Fd != 0) closed++; } };
class Person {
    String Name; int Age;
    void Rename(const char *n) { Name = n; }
};
class Team { Person Lead; String Title; };
class Greeter { String Who; Func<String(String)> Fmt; };
class Device { Handle Port; String Name; };
class Span {   /* a method taking its own class by value */
    String Label; int Lo; int Hi;
    Span Union(Span o) { Span r; r.Label = Label + o.Label; r.Lo = Lo < o.Lo ? Lo : o.Lo; r.Hi = Hi > o.Hi ? Hi : o.Hi; return r; }
    Span Relabel(Span o) { o.Label = "re"; return o; }
};

Person boss;
Person make(int i) { Person p; p.Name = f"p{i}"; p.Age = i; return p; }
Person get_boss() { return boss; }
int name_len(Person p) { return strlen(p.Name); }
int renamed_len(Person p) { p.Rename("a much longer name"); return strlen(p.Name); }
Handle open_port(int fd) { Handle h = Handle(fd); return move h; }
int port_of(Device d) { return d.Port.Fd; }

int main(int argc, char **argv) {
    printf("=== val-073 class values are values ===\n\n");

    printf("-- copies --\n");
    Person a; a.Name = "ann"; a.Age = 30;
    Person b = a;
    b.Name = "bob";
    check(strcmp(a.Name, "ann") == 0 && strcmp(b.Name, "bob") == 0, "copy-init is deep");
    Person c; c.Name = "old";
    c = a;
    a.Name = "zed";
    check(strcmp(c.Name, "ann") == 0, "assignment is deep");
    Team t1; t1.Lead = c; t1.Title = "t";
    Team t2 = t1;
    t1.Lead.Name = "changed";
    check(strcmp(t2.Lead.Name, "ann") == 0, "nested class field copied");
    Greeter g1; g1.Who = "x";
    String sfx = "!";
    g1.Fmt = (String s) => f"{s}{sfx}";
    Greeter g2 = g1;
    g1.Fmt = (String s) => f"<{s}>";
    check(strcmp(g2.Fmt("hi"), "hi!") == 0, "Func field copied with its environment");

    printf("\n-- returns and parameters --\n");
    boss.Name = "the boss";
    Person gb = get_boss();
    gb.Name = "me";
    check(strcmp(boss.Name, "the boss") == 0, "returning a global returns a copy");
    Person m = make(5);
    check(strcmp(m.Name, "p5") == 0, "returning a local moves it");
    check(name_len(m) == 2, "borrowed parameter");
    check(renamed_len(m) == 18 && strcmp(m.Name, "p5") == 0, "method call on a parameter changes a copy");

    printf("\n-- move-only --\n");
    {
        Handle h = open_port(3);
        Handle h2 = move h;
        check(h2.Fd == 3, "move hands a Handle over");
        Device d; d.Port.Fd = 9; d.Name = "dev";
        check(port_of(move d) == 9, "a move-only argument goes to the callee");
    }
    check(closed == 2, "each Handle closed once (by its owner)");

    printf("\n-- temporaries --\n");
    check(strcmp(make(3).Name, "p3") == 0, "field of a temporary");
    check(name_len(make(12)) == 3, "temporary argument");

    printf("\n-- List<Person> --\n");
    {
        List<Person> people;
        Person p; p.Name = "lee";
        people.Add(p);
        p.Name = "kim";
        people.Add(make(1));
        check(strcmp(people[0].Name, "lee") == 0 && strcmp(people[1].Name, "p1") == 0,
              "Add stores its own copy");
        Person q = people.Get(0);
        q.Name = "other";
        check(strcmp(people[0].Name, "lee") == 0, "Get returns a copy");
    }

    printf("\n-- no leaks --\n");
    long h0 = heap();
    for (int i = 0; i < 20000; i++) {
        Person p = make(i);
        Person q = p;
        q = make(i + 1);
        Team t; t.Lead = q; t.Title = p.Name;
        name_len(make(i));
        renamed_len(p);
        List<Person> xs; xs.Add(p); xs.Add(make(i));
        Person r = xs.Get(1);
        Greeter g; g.Fmt = (String s) => f"{s}{i}"; Greeter g3 = g;
        int c = i & 1;                       /* ?: over class values */
        Person v1 = c ? p : make(i);
        v1 = c ? make(i) : q;
        name_len(c ? p : make(i));
        int k = (c ? p : make(i)).Age + (c ? make(i) : make(i)).Age;
        String sl; sl = c ? "lit" : f"s{i}";    /* String ?: literal, assigned in the loop */
    }
    long grew = heap() - h0;
    check(grew < 4096, "heap doesn't grow over 20000 rounds");

    {   /* m[k] = v stores a copy of v and leaks nothing */
        auto m = Map<int, Person>();
        long h1 = 0;
        for (int i = 0; i < 20000; i++) {
            if (i == 200) h1 = heap();
            Person p = make(i);
            m[i % 50] = p;
            m[(i + 7) % 50] = make(i + 7);
        }
        check(heap() - h1 < 4096 && strcmp(m[3].Name, "p20003") == 0 && strcmp(m[10].Name, "p19960") == 0,
              "m[k] = v copies a class value and leaks nothing");
    }

    {   /* move x into a call that copies it leaks nothing */
        auto m = Map<int, Person>();
        long h1 = 0;
        int lens = 0;
        for (int i = 0; i < 20000; i++) {
            if (i == 200) h1 = heap();
            List<Person> xs;
            Person a = make(i);
            xs.Add(move a);
            Person b = make(i);
            lens += name_len(move b);
            Person c = make(i);
            m[i % 50] = move c;
        }
        check(heap() - h1 < 4096 && lens > 0 && strcmp(m[3].Name, "p19953") == 0,
              "move x into a call (Add, a by-value parameter, m[k] =) leaks nothing");
    }

    {   /* a class temporary in an if condition is destroyed on either branch */
        List<Person> xs; xs.Add(make(5));
        long h1 = 0;
        int odd = 0, early = 0;
        for (int i = 0; i < 20000; i++) {
            if (i == 200) h1 = heap();
            if (make(i).Age % 2) odd++;
            if (xs.Get(0).Age == 5 && strcmp(make(i).Name, "p3") != 0) early++;
            else continue;
        }
        check(heap() - h1 < 4096 && odd == 10000 && early == 19999,
              "a class temporary in an if condition is destroyed on either branch");
    }

    {
        Person pa = make(1), pb = make(2);
        Person c1 = argc > 5 ? pa : make(3);
        Person c2 = argc > 5 ? make(4) : pb;
        c1.Name = "changed";
        Handle ha = Handle(7), hb = Handle(8);
        Handle hc = argc > 5 ? move ha : move hb;
        String lit = argc > 5 ? pa.Name : "lit";
        check(c1.Age == 3 && c2.Age == 2 && strcmp(pa.Name, make(1).Name) == 0 && strcmp(pb.Name, make(2).Name) == 0
              && hc.Fd == 8 && strcmp(lit, "lit") == 0,
              "?: picks class values (copying a variable arm, moving a temporary) and String or literal");
    }

    Span s1; s1.Label = "a"; s1.Lo = 1; s1.Hi = 3;
    Span s2; s2.Label = "b"; s2.Lo = 2; s2.Hi = 9;
    Span u = s1.Union(s2);
    Span rl = s1.Relabel(s2);
    check(u.Lo == 1 && u.Hi == 9 && strcmp(u.Label, "ab") == 0
          && strcmp(rl.Label, "re") == 0 && strcmp(s2.Label, "b") == 0,
          "a method takes its own class by value (and copies it to change it)");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
