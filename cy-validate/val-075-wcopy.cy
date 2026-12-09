/* REQUIRES: -Wcopy */
/* val-075-wcopy.cy — -Wcopy reports the deep copies of class values that
 * remain, and only those (OOP 6c).  Built with -Wcopy, it prints 6
 * warnings (one per copy marked "warns" below) and must behave exactly as
 * without the flag.
 *
 * Each case checks the buffer: a reported copy gives the new value its own
 * String; a silent one moves, so the String is the same buffer.
 *
 * The message for every reason is shown in sketch/oop-wcopy.cy.
 *
 * Run: ./bin/classyc -g -Wcopy -I include cy-validate/val-075-wcopy.cy -eg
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

class Person { String Name; int Age; };
Person boss;
Person make(int i) { Person p; p.Name = f"p{i}"; p.Age = i; return p; }
#define BUF(x) ((long) (char *) (x).Name)

/* warns: assigns to its parameter, so it gets its own copy */
long relabel(Person p, long caller) { p.Age = 9; return BUF(p) != caller; }
/* silent: only reads the parameter */
long peek(Person p, long caller) { return BUF(p) == caller; }

int main() {
    printf("=== val-075 -Wcopy ===\n\n");

    printf("-- silent: moves --\n");
    Person a = make(1);
    long abuf = BUF(a);
    Person b = a;
    check(BUF(b) == abuf, "last use of a local: no warning, same buffer");
    Person c = make(2);
    long cbuf = BUF(c);
    boss = c;
    check(BUF(boss) == cbuf, "assigning a dead local: no warning, same buffer");
    Person d = make(3);
    check(peek(d, BUF(d)), "a parameter only read: no warning, shared");

    printf("\n-- reported: copies --\n");
    Person e = make(4);
    Person f = e;                                   /* warns: e used again */
    check(BUF(f) != BUF(e) && strcmp(f.Name, e.Name) == 0, "a value used again is copied");
    Person g = boss;                                /* warns: a global */
    check(BUF(g) != BUF(boss), "a global is copied");
    Person k = make(6);
    Person *keep = &k;
    Person h = k;                                   /* warns: address taken */
    check(BUF(h) != BUF(*keep), "a value whose address is kept is copied");
    check(relabel(e, BUF(e)), "a parameter the function assigns is copied on entry");
    static Person s;
    s = make(5);
    Person i = s;                                   /* warns: a static */
    check(BUF(i) != BUF(s), "a static is copied");

    printf("\n-- no leaks --\n");
    long h0 = heap();
    for (int n = 0; n < 20000; n++) {
        Person p = make(n);
        Person q = p;                               /* warns: p used again */
        if (q.Age != p.Age) failed++;
        Person r = q;
        boss = r;
    }
    check(heap() - h0 < 4096, "heap doesn't grow over 20000 rounds");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
