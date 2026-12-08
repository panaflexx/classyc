/* oop-3c-typetests.cy — OOP 3c: GetType (), x is C, x as C.
 * Downcast tests read the object header (polymorphic classes); upcasts are
 * static.  Also: null operands, value objects, multi-level hierarchies, a
 * header after plain-base fields, a user GetType, `is` / `as` still usable
 * as identifiers, and a caught exception narrowed with `as`.
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-3c-typetests.cy -eg
 */
#include <stdio.h>
#include <string.h>

class Shape { String tag; virtual double Area() { return 0; } };
class Rect : Shape {
    double w, h;
    Rect(double w, double h) { this.w = w; this.h = h; }
    override double Area() { return w * h; }
};
class Square : Rect { Square(double s) : base(s, s) { } };
class Circle : Shape {
    double r;
    Circle(double r) { this.r = r; }
    override double Area() { return 3 * r * r; }
};

class Plain { int a; long b; };
class Animal : Plain { virtual String Speak() { return "..."; } };
class Bird : Animal { override String Speak() { return "tweet"; } };
class Fish : Animal { int fins; };

class Point { int x, y; };
class Named { String GetType() { return "mine"; } };

class AppError : Exception { AppError(String m) : base(m) { } virtual int Code() { return 1; } };
class IoError : AppError { int fd; IoError(int fd) : base("io") { this.fd = fd; } };

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

int main() {
    Shape *s = new Square(3);
    check(s is Square && s is Rect && s is Shape && !(s is Circle), "is: dynamic type and its bases");
    Rect *r = s as Rect;
    Circle *c = s as Circle;
    check(r != 0 && r.w == 3 && c == 0, "as: success yields the object, failure null");
    check((s as Square) == (Square *) s, "as keeps the address");
    check(strcmp(s.GetType().Name, "Square") == 0 && s.GetType() == typeinfo<Square>(),
          "GetType () through a base pointer");
    check(s.GetType().Is(typeinfo<Rect>()) && !s.GetType().Is(typeinfo<Circle>()), "TypeInfo.Is");

    Shape *none = 0;
    check(!(none is Shape) && !(none is Circle) && (none as Circle) == 0, "null is nothing");

    Circle cv = Circle(1);
    check(cv is Shape && (cv as Shape) == (Shape *) &cv, "value object, static upcast");
    check(cv.GetType() == typeinfo<Circle>(), "GetType () on a value");

    Animal *a = new Bird();
    check(a is Bird && !(a is Fish) && strcmp((a as Bird).Speak(), "tweet") == 0,
          "header after plain-base fields");

    Point p;
    check(p.GetType() == typeinfo<Point>() && strcmp(p.GetType().Name, "Point") == 0,
          "GetType () on a non-polymorphic class is static");
    Named nm;
    check(strcmp(nm.GetType(), "mine") == 0, "a user-defined GetType wins");

    int is = 2, as = 3;
    check(is + as == 5 && is < as, "is / as stay ordinary identifiers");

    int fd = -1;
    try { throw new IoError(7); }
    catch (AppError e) { IoError *io = e as IoError; if (io != 0) fd = io.fd; }
    check(fd == 7, "narrow a caught exception with as");

    delete a;
    delete s;
    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
