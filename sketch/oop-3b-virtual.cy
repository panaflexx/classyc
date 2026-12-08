/* oop-3b-virtual.cy — OOP 3b: virtual / override / abstract methods.
 * Dispatch through base pointers, inherited and multi-level overrides,
 * implicit-this virtual calls, base.M (), constructor-time dispatch (base
 * version, as in C++), delete through a base pointer, abstract classes,
 * a polymorphic class below a plain base, stack objects, List of base
 * pointers, a virtual destructor, catch + virtual call.
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-3b-virtual.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

char log_[256];
void note(const char *s) { strcat(log_, s); }

class Shape {
    String name;
    String seen;
    Shape(String n) { name = n; seen = Kind(); }    /* runs Shape.Kind (C++ rule) */
    virtual String Kind() { return "shape"; }
    abstract double Area();
    virtual double Scale() { return 1; }
    String Describe() { return Kind() + ":" + name; } /* implicit this.Kind () */
    double Scaled() { return Area() * Scale(); }
    ~Shape() { note("~S"); }
};

class Rect : Shape {
    double w, h;
    Rect(double w, double h) : base("rect") { this.w = w; this.h = h; }
    override String Kind() { return "rect"; }
    override double Area() { return w * h; }
    ~Rect() { note("~R"); }
};

class Square : Rect {
    Square(double s) : base(s, s) { name = "square"; }
    override String Kind() { return "sq/" + base.Kind(); }
    override double Scale() { return 2; }
    ~Square() { note("~Q"); }
};

class Circle : Shape {
    double r;
    Circle(double r) : base("circle") { this.r = r; }
    override double Area() { return 3 * r * r; }   /* Kind () inherited */
};

/* A polymorphic class below a plain base: the header follows the base fields. */
class Plain { int a; Plain() { a = 5; } };
class Animal : Plain {
    int legs;
    Animal() { legs = 4; }
    virtual String Speak() { return "..."; }
    int Legs() { return legs + a; }
};
class Bird : Animal {
    Bird() { legs = 2; }
    override String Speak() { return "tweet"; }
};

/* Virtual destructor only: still polymorphic for delete. */
class Res { virtual ~Res() { note("~Res"); } };
class File : Res { int fd; ~File() { note("~File"); } };

class AppError {
    String msg;
    AppError(String m) { msg = m; }
    virtual int Code() { return 1; }
};
class IoError : AppError {
    IoError(String m) : base(m) { }
    override int Code() { return 74; }
};

typedef Shape *ShapeP;
int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

double total(List<ShapeP> *xs) {
    double t = 0;
    for (int i = 0; i < xs.Count(); i++) t += xs.Get(i).Area();
    return t;
}

int main() {
    Shape *s = new Square(3);
    check(s.Area() == 9, "override reached through a base pointer (2 levels)");
    check(strcmp(s.Kind(), "sq/rect") == 0, "base.Kind () inside an override");
    check(strcmp(s.Describe(), "sq/rect:square") == 0, "implicit-this virtual call");
    check(s.Scaled() == 18, "two virtuals from a base method");
    check(strcmp(s.seen, "shape") == 0, "constructor-time call uses the base version");
    Rect *rp = (Rect *) s;
    check(rp.Area() == 9 && strcmp(rp.Kind(), "sq/rect") == 0, "dispatch through a middle class");
    log_[0] = 0;
    delete s;
    check(strcmp(log_, "~Q~R~S") == 0, "delete through a base pointer runs all destructors");

    Shape *c = new Circle(1);
    check(c.Area() == 3 && strcmp(c.Kind(), "shape") == 0, "inherited virtual (no override)");

    Rect r = Rect(2, 5);
    Shape *pr = &r;
    check(pr.Area() == 10 && strcmp(pr.Describe(), "rect:rect") == 0, "stack object dispatch");

    List<ShapeP> xs;
    xs.Add(c);
    xs.Add(pr);
    check(total(&xs) == 13, "List of base pointers");

    Animal *a = new Bird();
    Plain *pl = a;
    check(strcmp(a.Speak(), "tweet") == 0 && a.Legs() == 7 && pl.a == 5,
          "polymorphic class below a plain base");
    delete a;

    Res *res = new File();
    log_[0] = 0;
    delete res;
    check(strcmp(log_, "~File~Res") == 0, "virtual destructor via a base pointer");

    TypeInfo *ti = typeinfo<Square>();
    check(ti.VTable != 0 && ti.Free != 0 && typeinfo<Plain>().VTable == 0, "TypeInfo vtable");
    check(ti.Field("__type") == 0 && ti.NFields == 4, "header is not a reflected field");

    int code = 0;
    try { throw new IoError("disk"); }
    catch (AppError e) { code = e.Code(); }
    check(code == 74, "virtual call on a caught base exception");

    delete c;
    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
