/* oop-5d-constraints.cy -- generic constraints (OOP 5d): <T : Base>, <T : I>.
 *
 * Run: ./bin/classyc -I include sketch/oop-5d-constraints.cy -eg
 * Expect: ALL PASSED
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int fails = 0;
void check(int c, const char *what) { if (!c) { printf("FAIL %s\n", what); fails++; } }

class Animal {
    String Name;
    Animal(String n) { Name = n; }
    virtual String Sound() { return "..."; }
    virtual int Legs() { return 4; }
};
class Dog : Animal { Dog(String n) : base(n) {} override String Sound() { return "woof"; } };
class Puppy : Dog { Puppy(String n) : base(n) {} override String Sound() { return "yip"; } };
class Bird : Animal { Bird(String n) : base(n) {} override String Sound() { return "tweet"; } override int Legs() { return 2; } };

interface Sized { int Size(); };
class Box { int W; Box(int w) { W = w; } int Size() { return W; } };
class Crate { int N; Crate(int n) { N = n; } int Size() { return N * 10; } };

interface Named { String Label { get; } };
class Tag { String Label { get; set; } };

/* A generic class constrained to a base class. */
class Cage<T : Animal> {
    List<T*> Items;
    void Add(T *a) { Items.Add(a); }
    int TotalLegs() { int n = 0; for (int i = 0; i < Items.Count(); i++) n += Items[i].Legs(); return n; }
    String Loudest() { return Items[Items.Count() - 1].Sound(); }
};

/* Generic functions constrained to a base class and to an interface. */
String Speak<T : Animal>(T *a) { return a.Sound(); }
T *Biggest<T : Sized>(T *a, T *b) { return a.Size() >= b.Size() ? a : b; }
String LabelOf<T : Named>(T *x) { return x.Label; }

/* Two parameters, one constrained. */
class Pair<K, V : Animal> { K Key; V *Val; };

/* A constrained generic method (on a generic class; U inferred from U *a). */
class Herd<T> {
    T Count;
    int Feed<U : Animal>(U *a) { this.Count++; return a.Legs(); }
};

int main() {
    Cage<Dog> dogs;
    Dog *d = new Dog("rex");
    Puppy *p = new Puppy("bit");
    dogs.Add(d);
    dogs.Add(p);                         /* a Puppy is a Dog */
    check(dogs.TotalLegs() == 8, "Cage<Dog>.TotalLegs");
    check(strcmp(dogs.Loudest(), "yip") == 0, "virtual call through T");

    Cage<Animal> zoo;
    Bird *b = new Bird("tweety");
    zoo.Add(d); zoo.Add(b);
    check(zoo.TotalLegs() == 6, "Cage<Animal> mixes subclasses");

    check(strcmp(Speak(b), "tweet") == 0, "Speak<Bird>");
    check(strcmp(Speak(p), "yip") == 0, "Speak<Puppy>");

    Box *x = new Box(3), *y = new Box(5);
    check(Biggest(x, y) == y, "Biggest<Box>");
    Crate *c1 = new Crate(1), *c2 = new Crate(2);
    check(Biggest(c1, c2).N == 2, "Biggest<Crate>");

    Tag *t = new Tag(); t.Label = "red";
    check(strcmp(LabelOf(t), "red") == 0, "interface with a property");

    Pair<int, Dog> pr; pr.Key = 1; pr.Val = d;
    check(pr.Key == 1 && strcmp(pr.Val.Sound(), "woof") == 0, "Pair<int, Dog>");

    Herd<int> h;
    check(h.Feed(b) == 2 && h.Feed(d) == 4 && h.Count == 2, "Herd.Feed<U : Animal>");

    delete d; delete p; delete b; delete x; delete y; delete c1; delete c2; delete t;
    if (fails == 0) printf("ALL PASSED\n");
    return fails;
}
