/* Test 157: Generic constraint violations (errors expected) */
#include <stdio.h>
interface Sized { int Size(); }
class Animal { int Legs; };
class Rock { int Weight; };
class Box<T : Animal> { T Item; };
class Bag<T : Sized> { T *Item; };
T Biggest<T : Sized>(T *a, T *b) { return a.Size() > b.Size() ? *a : *b; }
int main() {
    Box<Rock> b;
    Bag<Animal> g;
    Rock r1, r2;
    Biggest(&r1, &r2);
    Box<int> bi;
    return 0;
}
