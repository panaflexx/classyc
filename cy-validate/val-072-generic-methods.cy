/* val-072-generic-methods.cy — generic methods behave like ordinary methods.
 *
 *   T Pick<T> (T a, T b)              return type T before <T> is declared
 *   ... { return Offset > 0 ? a : b; }   bare member names mean this.Offset
 *   class Calc { ... }                generic methods in a non-generic class
 *   static T Max<T> (T a, T b)        Calc.Max (3, 8)
 *   int Count<T> (List<T> *xs)        T inferred from a List<T> argument
 *   Depth (x, n - 1) / Same (x)       bare calls, recursive or inherited
 *
 * All of these used to fail: a bare field was "undeclared", `T Pick<T>`
 * broke the whole class ("'class' is a reserved keyword"), a generic method
 * in a plain class was "not found", static ones had "no static method", and
 * a generic method declared in a base class was "no member".
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-072-generic-methods.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

class Base {
    int Scale;
    Base() { Scale = 10; }
    int Twice(int x) { return 2 * x; }
    T Same<T>(T x) { return x; }
};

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
    int Count<T>(List<T> *xs) { return xs.Count() + Offset; }   /* xs.Count is List's */
    int Depth<T>(T x, int n) { return n == 0 ? Offset : 1 + Depth(x, n - 1); }
    T Via<T>(T x) { return Same(x); }
};

class Box<T> {
    T Val;
    int Hits;
    Box(T v) { Val = v; Hits = 0; }
    U Echo<U>(U x) { Hits++; return x; }
};

int main() {
    Calc c;
    check(c.Pick(1, 2) == 1 && c.Pick(1.5, 2.5) == 1.5, "return type T, bare field");
    check(c.Add(3) == 18, "own and inherited fields");
    check(c.Dbl(4) == 8, "bare inherited method");
    check(strcmp(c.Tag(7), "calc:7") == 0, "bare property");
    check(c.Shadow(9) == 9, "a parameter shadows the field");
    check(Calc.Max(3, 8) == 8 && Calc.Max(2.5, 1.0) == 2.5, "static generic method");
    List<int> xs; xs.Add(1); xs.Add(2);
    check(c.Count(&xs) == 7, "T from a List<T> argument; same-named member call inside");
    check(c.Depth(1.5, 3) == 8, "bare recursive call");
    check(c.Same(4) == 4 && c.Via(6) == 6, "inherited generic method, called and bare");
    Box<int> b = Box<int>(1);
    check(b.Echo(3.5) == 3.5 && b.Hits == 1, "generic method of a generic class");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
