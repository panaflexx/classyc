/* val-070-generic-constraints.cy — generic constraints (OOP 5d).
 *
 *   class Cage<T : Animal>          T must be Animal or derive from it
 *   int Count<T : Sized>(T *x)      T must have Sized's methods / properties
 *   int Feed<U : Animal>(U *a)      on generic methods too
 *
 * A type argument that doesn't meet its constraint is one error at the use
 * (`Cage<Rock>`: "Rock does not derive from Animal"), not errors from
 * inside the expanded body -- see sketch/oop-5d-constraints-errors.cy.
 * Also covered: a generic function / method infers T from a `T *x`
 * parameter (it used to infer String for any pointer argument).
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-070-generic-constraints.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

class Animal {
    String Name;
    Animal(String n) { Name = n; }
    virtual int Legs() { return 4; }
    virtual String Sound() { return "..."; }
};
class Dog : Animal { Dog(String n) : base(n) {} override String Sound() { return "woof"; } };
class Bird : Animal {
    Bird(String n) : base(n) {}
    override int Legs() { return 2; }
    override String Sound() { return "tweet"; }
};

interface Sized { int Size(); };
interface Labeled { String Label { get; } };
class Box { int W; Box(int w) { W = w; } int Size() { return W; } };
class Crate { int N; Crate(int n) { N = n; } int Size() { return N * 10; } String Label => "crate"; };

class Cage<T : Animal> {
    List<T*> Items;
    void Add(T *a) { Items.Add(a); }
    int Legs() { int n = 0; for (int i = 0; i < Items.Count(); i++) n += Items[i].Legs(); return n; }
};

T *Bigger<T : Sized>(T *a, T *b) { return a.Size() >= b.Size() ? a : b; }
String Describe<T : Labeled>(T *x) { return f"{x.Label}"; }
String Speak<T : Animal>(T *a) { return a.Sound(); }

class Herd<T> {
    T Fed;
    int Feed<U : Animal>(U *a) { this.Fed++; return a.Legs(); }
};

int main() {
    printf("=== val-070: generic constraints ===\n");
    Dog *d = new Dog("rex");
    Bird *b = new Bird("tweety");

    Cage<Animal> zoo;
    zoo.Add(d); zoo.Add(b);
    check(zoo.Legs() == 6, "Cage<Animal> holds subclasses");
    Cage<Dog> kennel;
    kennel.Add(d);
    check(kennel.Legs() == 4, "Cage<Dog>");

    check(strcmp(Speak(d), "woof") == 0 && strcmp(Speak(b), "tweet") == 0,
          "Speak<T : Animal> infers T from T *a");

    Box *x = new Box(3), *y = new Box(5);
    Crate *c1 = new Crate(1), *c2 = new Crate(2);
    check(Bigger(x, y) == y && Bigger(c2, c1) == c2, "Bigger<T : Sized> for two classes");
    check(strcmp(Describe(c1), "crate") == 0, "interface constraint with a property");

    Herd<int> h;
    check(h.Feed(b) + h.Feed(d) == 6 && h.Fed == 2, "constrained generic method");

    delete d; delete b; delete x; delete y; delete c1; delete c2;
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
