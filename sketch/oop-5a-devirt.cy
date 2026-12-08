/* oop-5a-devirt.cy — OOP 5a: devirtualization.
 * A virtual call through a pointer to class S becomes a direct (inlinable)
 * call when S and every class derived from S run the same body for that
 * method: it is never overridden below S, or it is sealed.  Calls that can
 * reach an override keep the vtable.  Checks that every kind of call still
 * reaches the right body -- including an override declared after the call
 * site -- then times a hot loop (compare with -fno-devirt).
 * Expect ALL PASSED in -eg / -ei / -el and AOT, and with -fno-devirt.
 *   ./bin/classyc -I include -O2 sketch/oop-5a-devirt.cy -eg
 *   ./bin/classyc -I include -O2 -fno-devirt sketch/oop-5a-devirt.cy -eg
 */
#include <stdio.h>
#include <time.h>

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

class Animal {
    int Legs;
    virtual int Sound() { return 1; }          /* overridden by Dog only */
    virtual int Weight() { return 10; }        /* never overridden: direct everywhere */
    abstract int Kind();
};

class Dog : Animal {
    override int Sound() { return 2; }
    override int Kind() { return 100; }
};

class Puppy : Dog {
    sealed override int Kind() { return 101; }  /* sealed: direct through Puppy* */
};

int through_base(Animal *a) { return a.Sound() * 1000 + a.Weight() * 10 + a.Kind(); }
int through_dog(Dog *d) { return d.Sound() + d.Kind(); }   /* Kind: Dog or Puppy -> vtable */

/* Cat is declared after the functions that call through Animal* */
class Cat : Animal {
    override int Kind() { return 200; }
    override int Weight() { return 4; }        /* ...so Animal.Weight is no longer final */
};

/* a leaf hierarchy for the timing loop */
class Counter {
    long N;
    virtual void Step(long k) { N += k; }
};
class Doubler : Counter {
    override void Step(long k) { N += 2 * k; }
};
class Tally {
    long N;
    virtual void Step(long k) { N += k; }      /* no subclass at all */
};

static double secs(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }

int main() {
    Dog *d = new Dog();
    Puppy *p = new Puppy();
    Cat *c = new Cat();
    check(through_base(d) == 2000 + 100 + 100, "Dog through Animal*");
    check(through_base(p) == 2000 + 100 + 101, "Puppy through Animal*");
    check(through_base(c) == 1000 + 40 + 200, "Cat (declared after the caller) through Animal*");
    check(through_dog(p) == 2 + 101 && through_dog(d) == 2 + 100, "Kind through Dog* reaches Puppy's");
    check(p.Kind() == 101 && p.Weight() == 10, "through Puppy*: sealed and never-overridden methods");
    check(c.Weight() == 4 && c.Sound() == 1, "through Cat*: its own override, an inherited body");

    Counter *cs[2];
    cs[0] = new Counter(); cs[1] = new Doubler();
    for (int i = 0; i < 2; i++) cs[i].Step(5);
    check(cs[0].N == 5 && cs[1].N == 10, "an overridden method still dispatches");

    long n = 100000000;
    Tally *t = new Tally();
    double t0 = secs();
    for (long i = 0; i < n; i++) t.Step(i & 3);
    double t1 = secs();
    check(t.N == n / 4 * 6, "100M calls of a method nothing overrides");
    printf("  (%.3f s for %ld calls)\n", t1 - t0, n);

    delete d; delete p; delete c; delete cs[0]; delete cs[1]; delete t;
    printf(fails == 0 ? "ALL PASSED\n" : "%d FAILED\n", fails);
    return fails != 0;
}
