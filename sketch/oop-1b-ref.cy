/* oop-1b-ref.cy — OOP stage 1b: Ref<I>, the non-owning two-word view.
 * Covers ref<I>(x), implicit conversions to Ref<I> (from C*, Any<I>* or *h) for args, init,
 * assignment and return, List<Ref<I>> by value, and that views never destroy.
 *   ./bin/classyc -I include sketch/oop-1b-ref.cy -eg   -> ALL PASSED
 */
#include <stdio.h>
#include "list.h"
interface Shape { double area(); String name(); void grow(double k); }
int dtors = 0;
class Circle { double r; Circle(double r){this.r=r;} double area(){return 3.0*r*r;} String name(){return "circle";} void grow(double k){r*=k;} ~Circle(){dtors++;} };
class Sq     { double s; Sq(double s){this.s=s;} double area(){return s*s;} String name(){return "sq";} void grow(double k){s*=k;} ~Sq(){dtors++;} };

double area_of(Ref<Shape> s) { return s.area(); }
Ref<Shape> pick(Circle *c, Sq *q, int which) { if (which) return c; return q; }

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

int main() {
    Circle c = Circle(1.0);
    Sq *q = new Sq(2.0);

    Ref<Shape> r = &c;                              // decl init from C*
    check(sizeof(r) == 16, "Ref is two words");
    check(area_of(r) == 3.0, "pass Ref by value");
    check(area_of(&c) == 3.0, "implicit C* -> Ref<I> argument");
    check(area_of(ref<Shape>(q)) == 4.0, "explicit ref<I>(C*)");

    r = q;                                          // assignment from C*
    check(r.area() == 4.0 && r.name().equals("sq"), "assignment retargets view");
    r.grow(2.0);
    check(q->area() == 16.0, "view mutates the underlying object");

    check(pick(&c, q, 1).area() == 3.0 && pick(&c, q, 0).area() == 16.0, "return C* as Ref<I>");

    Any<Shape>* h = any<Shape>(new Circle(2.0));
    check(area_of(h) == 12.0, "Any<I>* handle -> Ref<I> argument");
    check(area_of(*h) == 12.0, "Any<I> value (*h) -> Ref<I> argument");
    Ref<Shape> rh = ref<Shape>(h);
    check(rh.itab == h->itab && rh.data == h->data, "handle view shares data + itab");

    Ref<Shape> r2 = &c;
    check(r2.itab == ref<Shape>(&c).itab, "same class -> same shared itable");

    auto views = List<Ref<Shape>> ();               // by value in a collection
    views.Add (&c); views.Add (q); views.Add (h);
    double tot = 0; for (auto v in views) tot += v.area();
    check(tot == 3.0 + 16.0 + 12.0, "List<Ref<Shape>> by value");

    { Ref<Shape> tmp = q; tmp.area(); }             // view goes out of scope
    check(dtors == 0, "views never destroy their target");
    delete q; delete h;
    check(dtors == 2, "owners still destroy (q, h's Circle)");
    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
