/* oop-1c-direct-slots.cy — OOP 1c: itable slots point straight at class
 * methods when the types match the interface exactly, and keep a converting
 * thunk otherwise.  Expect ALL PASSED (and, with -d, see which slots are
 * `__mref_*` direct vs `__thunk_*`).
 *   ./bin/classyc -I include sketch/oop-1c-direct-slots.cy -eg
 */
#include <stdio.h>
#include "list.h"

interface Shape   { double area(); double scaled(double k); }
interface Named   { String name(); }
interface Counted { int Count(); }

/* Exact match: both slots direct. */
class Circle { double r; Circle(double r){this.r=r;} double area(){return 3.0*r*r;}
               double scaled(double k){return area()*k;} String name(){return "circle";} };
/* Mismatched types: int area() and float param need the converting thunk. */
class Pixel  { int w; Pixel(int w){this.w=w;} int area(){return w*w;}
               double scaled(float k){return (double)(w*w)*k;} };
/* Overloads: the arity/type-matching one is chosen. */
class Multi  { double a(){return 1;} double area(){return 7.0;} int area(int x){return x;}
               double scaled(double k){return 7.0*k;} };

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

int main() {
    Circle c = Circle(1.0);
    Pixel p = Pixel(3);
    Multi m;
    Ref<Shape> rc = &c, rp = &p, rm = &m;
    check(rc.area() == 3.0 && rc.scaled(2.0) == 6.0, "direct slots (exact types)");
    check(rp.area() == 9.0, "int area() converted to double via thunk");
    check(rp.scaled(0.5) == 4.5, "double arg converted to float via thunk");
    check(rm.area() == 7.0 && rm.scaled(2.0) == 14.0, "overload chosen by arity");

    Ref<Named> rn = &c;                         /* same class, second interface */
    check(rn.name().equals("circle") && rc.area() == 3.0, "class erased to two interfaces");

    auto xs = List<int> ();
    xs.Add (1); xs.Add (2); xs.Add (3);
    Ref<Counted> cnt = &xs;                     /* method of a generic class */
    check(cnt.Count() == 3, "generic class method in a direct slot");

    Any<Shape>* h = any<Shape>(new Circle(2.0));
    check(h->area() == 12.0, "Any<I>* through a direct slot");
    delete h;
    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
