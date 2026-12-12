/* Single inheritance, virtual / abstract / sealed, is / as, construction order. */
#include <stdio.h>
#include "list.h"

class Shape {
    String Name;
    Shape(String name) { Name = name; printf("  Shape() for %s sees Kind %s\n", name, Kind()); }
    abstract double Area();
    virtual String Kind() { return "shape"; }
    virtual String Describe() { return Name + " (" + Kind() + ")"; }
    virtual ~Shape() { printf("  ~Shape %s\n", Name); }
};

class Rect : Shape {
    double W, H;
    Rect(String name, double w, double h) : base(name) { W = w; H = h; }
    override double Area() { return W * H; }
    override String Kind() { return "rect"; }
    ~Rect() { printf("  ~Rect %s\n", Name); }
};

class Square : Rect {
    Square(String name, double s) : base(name, s, s) { }
    sealed override String Kind() { return "square"; }
    override String Describe() { return "[" + base.Describe() + "]"; }
};

class Circle : Shape {
    double R;
    Circle(String name, double r) : base(name) { R = r; }
    override double Area() { return 3.14159 * R * R; }
    override String Kind() { return "circle"; }
};

int main() {
    printf("construct:\n");
    auto shapes = List<Shape*>();
    shapes.owns();                                   /* the list deletes its shapes */
    shapes.Add(new Rect("r", 2, 3));
    shapes.Add(new Square("s", 2));
    shapes.Add(new Circle("c", 1));

    printf("dispatch:\n");
    for (Shape *s in shapes) printf("  %-16s area %5.2f  type %s\n", s.Describe(), s.Area(), s.GetType().Name);

    printf("is / as:\n");
    for (Shape *s in shapes) {
        Rect *r = s as Rect;                         /* null unless s is a Rect (or below) */
        printf("  %s: is Rect %d, is Square %d, as Rect %s\n", s.Name, s is Rect, s is Square,
               r != 0 ? "ok" : "null");
    }

    printf("destroy (scope exit; virtual ~Shape runs derived first):\n");
    return 0;
}
