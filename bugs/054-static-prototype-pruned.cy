/* CY-FLAGS: -O2
 * bugs/054: a static function called through its prototype was pruned.
 * midopt's dead-static pass (C16) follows each reference to its N_FUNC_DEF,
 * but a call checked before the definition refers to the prototype
 * (`static void later (Box *b);`), and check marks the prototype used, not
 * the definition.  At -O2 the definition was dropped: the JIT called a NULL
 * stub (SIGSEGV) and an AOT object had an undefined `later`.  Found by the
 * dungeon example's release build.  A reference through a prototype now
 * keeps the definition of that name. */
#include <stdio.h>

class Box {
    int N;
    Box(int n) { N = n; }
};

static void later(Box *b);
static int chain(Box *b);

static void first(Box *b) { later(b); }

/* only reached from inside another prototype-called function */
static int deeper(int x) { return x * 2; }
static int chain(Box *b) { return deeper(b.N) + 1; }

static void later(Box *b) {
    b.N += 10;
}

int main() {
    Box *b = new Box(1);
    first(b);
    int r = chain(b);
    printf("N=%d chain=%d\n", b.N, r);
    int ok = b.N == 11 && r == 23;
    delete b;
    if (!ok) {
        printf("FAIL\n");
        return 1;
    }
    printf("ok\n");
    return 0;
}
