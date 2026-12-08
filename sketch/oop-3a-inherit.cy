/* oop-3a-inherit.cy — OOP 3a: single inheritance without virtuals.
 * Base as layout prefix, inherited fields and methods, implicit upcast,
 * : base (...) ctor chaining, base-first ctors / derived-first dtors,
 * base.M (), TypeInfo.Base, catch by base class.
 * Expect ALL PASSED in -eg / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-3a-inherit.cy -eg
 */
#include <stdio.h>
#include <string.h>

char log_[256];
void note(const char *s) { strcat(log_, s); }

class Shape {
    String name;
    int id;
    Shape(String n) { name = n; id = 7; note("S"); }
    ~Shape() { note("~S"); }
    String Describe() { return name; }
    int Twice() { return id * 2; }
};

class Rect : Shape {
    double w, h;
    Rect(double w, double h) : base("rect") { this.w = w; this.h = h; note("R"); }
    ~Rect() { note("~R"); }
    double Area() { return w * h; }
    String Describe() { return "rect!"; }          /* hides Shape.Describe (no virtuals yet) */
    String Both() { return base.Describe() + "/" + Describe(); }
};

class Square : Rect {
    Square(double s) : base(s, s) { name = "square"; note("Q"); }
};

class Counter { int n; Counter() { n = 41; } void Inc() { n++; } };
class Tally : Counter { int extra; };                 /* implicit ctor chains Counter() */

class AppError : Exception { AppError(String m) : base(m) { } };
class ParseError : AppError { int Col; ParseError(String m, int c) : base(m) { Col = c; } };

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

double area_of(Rect *r) { return r.Area(); }
String name_of(Shape *s) { return s.name; }

int main() {
    Square *q = new Square(3);
    check(strcmp(log_, "SRQ") == 0, "constructors run base-first");
    check(q.Area() == 9 && q.w == 3, "inherited method and field (2 levels)");
    check(q.Twice() == 14 && q.id == 7, "grandparent method and field");
    check(area_of(q) == 9, "implicit upcast Square* -> Rect* argument");
    Shape *s = q;
    check(s == (Shape*) q && strcmp(name_of(q), "square") == 0, "upcast keeps the address");
    check(strcmp(s.Describe(), "square") == 0 && strcmp(q.Describe(), "rect!") == 0,
          "static dispatch by declared type (no virtuals yet)");
    check(strcmp(q.Both(), "square/rect!") == 0, "base.M () calls the base version");
    log_[0] = 0;
    delete q;
    check(strcmp(log_, "~R~S") == 0, "destructors run derived-first");

    Tally t;
    t.Inc();
    check(t.n == 42, "implicit constructor chains the base default constructor");

    TypeInfo *ti = typeinfo<Square>();
    check(ti.Base == typeinfo<Rect>() && ti.Base.Base == typeinfo<Shape>() && ti.Base.Base.Base == 0,
          "TypeInfo.Base chain");
    check(ti.NFields == 4 && ti.Field("name").Offset == 0, "base fields are a layout prefix");

    int caught = 0;
    try { throw new ParseError("bad", 3); }
    catch (AppError e) { caught = strcmp(e.Message, "bad") == 0 ? 1 : -1; }
    check(caught == 1, "catch (Base e) catches a derived exception");

    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
