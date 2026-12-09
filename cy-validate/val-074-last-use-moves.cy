/* val-074-last-use-moves.cy — the compiler moves instead of copying when
 * the source is never used again, and a moved-from value isn't destroyed
 * (OOP 6b).
 *
 *   P b = a;        a never read again: b takes a's Strings (same buffer)
 *   keep = r;       same for assignment
 *   in a loop       a value read again on the next pass is still copied
 *   &x kept        a value whose address the program takes (`poke (&x)`,
 *                   `Func f = x.Method`) is copied, not moved
 *   move h          h's destructor doesn't run at scope exit (drop flag),
 *                   on every path, including one that didn't move it
 *
 * Before: every copy deep-copied, and `Handle b = move a;` ran ~Handle for
 * both a and b (a's on zeroed fields).
 *
 * The errors for using a value after `move` are in
 * sketch/oop-moves-errors.cy.
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-074-last-use-moves.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include <malloc.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

int closed = 0;
class Handle { int Fd; Handle(int fd) { Fd = fd; } ~Handle() { closed++; } };
class Person { String Name; int Age; long Buf() { return (long) (char *) Name; } };
Person *kept;
void poke(Person *p) { kept = p; }
Person keep;
Person make(int i) { Person p; p.Name = f"p{i}"; p.Age = i; return p; }

int main(int argc, char **argv) {
    printf("=== val-074 last-use moves ===\n\n");

    printf("-- moves --\n");
    Person a = make(1);
    long abuf = (long) (char *) a.Name;
    Person b = a;
    check((long) (char *) b.Name == abuf, "init from a value never used again moves it");
    Person r = make(2);
    long rbuf = (long) (char *) r.Name;
    keep = r;
    check((long) (char *) keep.Name == rbuf, "assignment from a dead value moves it");

    printf("\n-- copies --\n");
    Person c = make(3);
    long cbuf = (long) (char *) c.Name;
    int same = 0;
    for (int i = 0; i < 3; i++) {
        Person t = c;
        if ((long) (char *) t.Name == cbuf) same++;
    }
    check(same == 0 && strcmp(c.Name, "p3") == 0, "a value read again in a loop is copied");
    Person d = make(4);
    Person e = d;
    check(strcmp(d.Name, "p4") == 0 && (char *) e.Name != (char *) d.Name, "a value read afterwards is copied");
    Person x = make(5);
    poke(&x);
    Person y = x;
    check((char *) kept->Name != (char *) y.Name, "a value whose address a call kept is copied");
    Person m = make(6);
    Func<long()> mbuf = m.Buf;
    Person n = m;
    check(mbuf() != n.Buf(), "a value with a method bound into a Func is copied");

    printf("\n-- drop flags --\n");
    { Handle h = Handle(1); Handle h2 = move h; }
    check(closed == 1, "a moved-from Handle isn't closed");
    { Handle h = Handle(2); if (argc > 100) { Handle h2 = move h; } }
    check(closed == 2, "one not moved on this path is closed once");
    { Handle h = Handle(3); Handle h2 = move h; h = Handle(4); }
    check(closed == 4, "assigned again after the move: both closed");

    printf("\n-- no leaks --\n");
    long h0 = heap();
    for (int i = 0; i < 20000; i++) {
        Person p = make(i);
        Person q = p;
        Person s = q;
        keep = s;
        Person u = make(i);
        if (i % 2) { Person v = move u; keep = v; }
    }
    check(heap() - h0 < 4096, "heap doesn't grow over 20000 rounds");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
