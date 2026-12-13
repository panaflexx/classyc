#include <stdio.h>
#include "list.h"

class Shape {
    String Name;
    Shape(String n) { Name = n; }
    abstract double Area();
    virtual ~Shape() { }
};
class Circle : Shape {
    double R;
    Circle(String n, double r) : base(n) { R = r; }
    override double Area() { return 3.14159 * R * R; }
};

int main() {
    auto shapes = List<Shape*>();
    shapes.Owns();                                  // the list deletes its shapes
    shapes.Add(new Circle("sun", 2));
    for (Shape *s in shapes)
        printf("%s: %.1f\n", s.Name, s.Area());     // String prints with %s, no cast
    auto big = shapes.Where((Shape *s) => s.Area() > 10);
    printf("%s\n", f"{big.Count()} big shape(s)");
    return 0;
}                                                   // everything is freed here
