/* Generics: functions, classes and methods, inference, and constraints. */
#include <stdio.h>
#include "list.h"

T Max<T>(T a, T b) { return a > b ? a : b; }

class Pair<K, V> {
    K Key; V Val;
    Pair(K k, V v) { Key = k; Val = v; }
    String Show() { return f"{Key}={Val}"; }
};

class Animal { String Name; virtual String Sound() { return "..."; } };
class Dog : Animal { override String Sound() { return "woof"; } };

class Cage<T : Animal> {                       /* T must be Animal or derive from it */
    T *Inside;
    String Noise() { return Inside.Name + " says " + Inside.Sound(); }
};

interface Sized { int Size(); }
class Crate { int N; int Size() { return N; } };
T *Bigger<T : Sized>(T *a, T *b) { return a.Size() >= b.Size() ? a : b; }

int Total<T>(List<T> *xs) { int n = 0; for (T x in xs) n += x; return n; }   /* T from List<T> */

class Calc { static T Pick<T>(T a, T b, int first) { return first ? a : b; } };

int main() {
    printf("Max: %d %g\n", Max(3, 9), Max(2.5, 1.5));
    Pair<String, int> p = Pair<String, int>("answer", 42);
    printf("Pair: %s\n", p.Show());

    Dog *d = new Dog(); d.Name = "Rex";
    Cage<Dog> c; c.Inside = d;
    printf("Cage: %s\n", c.Noise());

    Crate a, b; a.N = 3; b.N = 8;
    printf("Bigger: %d\n", Bigger(&a, &b).N);

    auto xs = List<int>(); xs.Add(1); xs.Add(2); xs.Add(3);
    printf("Total: %d, Pick: %s\n", Total(&xs), Calc.Pick("x", "y", 0));
    delete d;
    return 0;
}
