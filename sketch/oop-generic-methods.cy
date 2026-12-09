/* oop-generic-methods.cy -- generic methods: bare member names, return type T,
 * plain (non-generic) classes, static generic methods, List<T> inference.
 *
 * Run: ./bin/classyc -I include sketch/oop-generic-methods.cy -eg
 * Expect: ALL PASSED
 */
#include <stdio.h>
#include <string.h>
#include "list.h"
int fails = 0;
void check(int c, const char *w) { if (!c) { printf("FAIL %s\n", w); fails++; } }
class Animal { int Legs; Animal() { Legs = 4; } virtual int Size() { return Legs; } };
class Base { int Scale; Base() { Scale = 10; } int Twice(int x) { return 2 * x; } };
class Calc : Base {
    int Offset;
    String Name { get; set; }
    Calc() { Offset = 5; Name = "calc"; }
    T Pick<T>(T a, T b) { return Offset > 0 ? a : b; }
    int Add<T>(T x) { return (int) x + Offset + Scale; }
    int Dbl<T>(T x) { return Twice((int) x); }
    String Tag<T>(T x) { return f"{Name}:{x}"; }
    int Shadow<T>(T Offset) { return (int) Offset; }
    static T Max<T>(T a, T b) { return a > b ? a : b; }
    int Feed<U : Animal>(U *a) { return a.Size() + Offset; }
    int Count<T>(List<T> *xs) { int n = 0; xs.ForEach(x => n++); return n + Offset; }
};
class Box<T> {
    T Val;
    int Hits;
    Box(T v) { Val = v; Hits = 0; }
    U Map<U>(U fallback) { Hits++; return Val ? fallback : fallback; }
};
int main() {
    Calc c;
    check(c.Pick(1, 2) == 1, "T return, bare field");
    check(c.Pick(1.5, 2.5) == 1.5, "double T");
    check(c.Add(3) == 18, "own and inherited fields");
    check(c.Dbl(4) == 8, "bare inherited method");
    check(strcmp(c.Tag(7), "calc:7") == 0, "bare property");
    check(c.Shadow(9) == 9, "a parameter shadows the field");
    check(Calc.Max(3, 8) == 8, "static generic method");
    Animal *a = new Animal();
    check(c.Feed(a) == 9, "constrained");
    List<int> xs; xs.Add(1); xs.Add(2);
    check(c.Count(&xs) == 7, "List<T> param");
    Box<int> b = Box<int>(1);
    check(b.Map(3.5) == 3.5 && b.Hits == 1, "generic class, generic method, bare field");
    delete a;
    if (fails == 0) printf("ALL PASSED\n");
    return fails;
}
