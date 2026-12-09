/* oop-5d-constraints-errors.cy -- generic constraint diagnostics (OOP 5d).
 *
 * Run: ./bin/classyc -I include sketch/oop-5d-constraints-errors.cy -eg
 * Expect: exactly 9 errors, one each on lines 28, 29, 30, 34, 35, 36, 37, 38, 42
 * (and none inside the generic bodies).
 */
#include <stdio.h>

class Animal { virtual int Legs() { return 4; } };
class Dog : Animal { };
class Rock { int Weight; };

interface Sized { int Size(); };
interface Named { String Label { get; } };
class Box { int Size() { return 1; } };

class Cage<T : Animal> { T *Pet; int Legs() { return Pet.Legs(); } };
class Pair<K, V : Sized> { K Key; V *Val; int S() { return Val.Size(); } };
int Count<T : Sized>(T *a) { return a.Size(); }
String LabelOf<T : Named>(T *x) { return x.Label; }
class Herd<T> { int Feed<U : Animal>(U *a) { return a.Legs(); } };

int main() {
    Cage<Dog> ok1;            /* fine */
    Pair<int, Box> ok2;       /* fine */
    Box *b = new Box();
    Count(b);                 /* fine */
    Cage<Rock> bad1;          /* Rock does not derive from Animal */
    Cage<int> bad2;           /* not a class */
    Pair<int, Rock> bad3;     /* Rock has no Size */
    Rock *r = new Rock();
    Dog *d = new Dog();
    int n = 3;
    Count(r);                 /* Rock has no Size */
    Count(&n);                /* int is not a class */
    LabelOf(b);               /* Box has no property Label */
    LabelOf(d);               /* Dog neither */
    Herd<int> h; h.Feed(r);   /* Rock does not derive from Animal */
    return 0;
}

class Zoo<T : Nothing> { int Z; };   /* unknown constraint */
