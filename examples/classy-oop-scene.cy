/* classy-oop-scene.cy — a small vector-drawing scene, using ClassyC's OOP:
 *
 *   class C : Base          single inheritance, `: base (...)` constructor chaining
 *   virtual / override      dynamic dispatch through base pointers
 *   abstract                a method every concrete subclass must supply
 *   sealed override         an override nobody below may change
 *   base.M ()               call the overridden version
 *   x is C / x as C         runtime type tests and checked downcasts
 *   x.GetType ()            the dynamic TypeInfo (Name, Is, Fields)
 *   json (obj)              serialize any object from its field descriptors
 *
 * The scene is a List of Shape pointers; rendering, hit-testing, bounding
 * boxes and the "selection" all go through virtual methods, and a Group is a
 * Shape made of Shapes (the composite pattern).
 *
 * Build & run (JIT):  classyc -I include examples/classy-oop-scene.cy -eg
 */
#include <stdio.h>
#include <math.h>
#include "list.h"

/* ---- geometry ------------------------------------------------------- */
class Box {
    double X0, Y0, X1, Y1;
    Box(double x0, double y0, double x1, double y1) { X0 = x0; Y0 = y0; X1 = x1; Y1 = y1; }
};
/* (a class's own methods can't take it by value: it is incomplete there, as in C) */
Box box_union(Box a, Box b) {
    return Box(a.X0 < b.X0 ? a.X0 : b.X0, a.Y0 < b.Y0 ? a.Y0 : b.Y0,
               a.X1 > b.X1 ? a.X1 : b.X1, a.Y1 > b.Y1 ? a.Y1 : b.Y1);
}

/* ---- the shape hierarchy -------------------------------------------- */
class Shape {
    String Name;
    double X, Y;            /* position */
    Shape(String name, double x, double y) { Name = name; X = x; Y = y; }
    abstract double Area();
    abstract Box Bounds();
    abstract int Contains(double px, double py);
    virtual String Describe() { return Name + " at (" + (int) X + "," + (int) Y + ")"; }
    virtual void Move(double dx, double dy) { X += dx; Y += dy; }
    /* the innermost shape under a point (a Group answers with a child) */
    virtual Shape *Pick(double px, double py) { return Contains(px, py) ? this : 0; }
    virtual ~Shape() { }
};

class Rect : Shape {
    double W, H;
    Rect(String name, double x, double y, double w, double h) : base(name, x, y) { W = w; H = h; }
    override double Area() { return W * H; }
    override Box Bounds() { return Box(X, Y, X + W, Y + H); }
    override int Contains(double px, double py) { return px >= X && px <= X + W && py >= Y && py <= Y + H; }
    override String Describe() { return base.Describe() + " " + (int) W + "x" + (int) H; }
};

/* A square is a rect whose sides move together; nothing below may redefine Area. */
class Square : Rect {
    Square(String name, double x, double y, double s) : base(name, x, y, s, s) { }
    sealed override double Area() { return W * W; }
};

class Circle : Shape {
    double R;
    Circle(String name, double x, double y, double r) : base(name, x, y) { R = r; }
    override double Area() { return 3.14159265 * R * R; }
    override Box Bounds() { return Box(X - R, Y - R, X + R, Y + R); }
    override int Contains(double px, double py) { return (px - X) * (px - X) + (py - Y) * (py - Y) <= R * R; }
    override String Describe() { return base.Describe() + " r=" + (int) R; }
};

typedef Shape *ShapeP;

/* A group is a shape made of shapes: moving it moves its children. */
class Group : Shape {
    List<ShapeP> *Children;
    Group(String name) : base(name, 0, 0) { Children = new List<ShapeP>(); Children.owns(); }
    void Add(Shape *s) { Children.Add(s); }
    override double Area() {
        double a = 0;
        for (ShapeP s in Children) a += s.Area();
        return a;
    }
    override Box Bounds() {
        Box b = Children[0].Bounds();
        for (int i = 1; i < Children.Count(); i++) b = box_union(b, Children[i].Bounds());
        return b;
    }
    override int Contains(double px, double py) {
        for (ShapeP s in Children) if (s.Contains(px, py)) return 1;
        return 0;
    }
    override void Move(double dx, double dy) { for (ShapeP s in Children) s.Move(dx, dy); }
    override Shape *Pick(double px, double py) {
        for (int i = Children.Count() - 1; i >= 0; i--) {
            Shape *s = Children[i].Pick(px, py);
            if (s != 0) return s;
        }
        return 0;
    }
    override String Describe() { return Name + " (" + Children.Count() + " shapes)"; }
    ~Group() { delete Children; }   /* it owns its children */
};

/* ---- the scene ------------------------------------------------------ */
Shape *hit(List<ShapeP> *scene, double px, double py) {
    /* topmost first: the last shape drawn is on top */
    for (int i = scene.Count() - 1; i >= 0; i--)
        if (scene[i].Contains(px, py)) return scene[i];
    return 0;
}

void render_ascii(List<ShapeP> *scene, int w, int h) {
    for (int y = 0; y < h; y++) {
        printf("    |");
        for (int x = 0; x < w; x++) {
            Shape *top = hit(scene, x + 0.5, y + 0.5);
            Shape *s = top != 0 ? top.Pick(x + 0.5, y + 0.5) : 0;
            char c = '.';
            if (s is Circle) c = 'o';
            else if (s is Square) c = '#';
            else if (s is Rect) c = '=';
            putchar(c);
        }
        printf("|\n");
    }
}

int main() {
    auto scene = new List<ShapeP>();
    scene.owns();                       /* deleting the scene deletes its shapes */
    scene.Add(new Rect("floor", 0, 9, 40, 2));
    scene.Add(new Circle("sun", 33, 3, 2.5));
    Group *house = new Group("house");
    house.Add(new Square("walls", 6, 4, 5));
    house.Add(new Rect("door", 8, 6, 1, 3));
    house.Add(new Circle("window", 10, 5.5, 0.8));
    scene.Add(house);

    printf("== the scene ==\n");
    render_ascii(scene, 40, 11);

    printf("\n== describe (virtual Describe, through Shape*) ==\n");
    for (ShapeP s in scene)
        printf("    %-34s area %7.2f  type %s\n", (char *) s.Describe(), s.Area(), s.GetType().Name);

    printf("\n== hit tests (is / as) ==\n");
    double probes[4][2] = {{33, 3}, {8.5, 7}, {20, 5}, {1, 10}};
    for (int i = 0; i < 4; i++) {
        Shape *s = hit(scene, probes[i][0], probes[i][1]);
        if (s == 0) { printf("    (%g,%g): nothing\n", probes[i][0], probes[i][1]); continue; }
        printf("    (%g,%g): %s", probes[i][0], probes[i][1], (char *) s.Name);
        Circle *c = s as Circle;
        if (c != 0) printf(" -- a circle of radius %g", c.R);
        Group *g = s as Group;
        if (g != 0) printf(" -- a group; the point is on its %s", (char *) g.Pick(probes[i][0], probes[i][1]).Name);
        printf("\n");
    }

    printf("\n== move the house (Group.Move overrides; children follow) ==\n");
    Box before = house.Bounds();
    house.Move(14, 0);
    Box after = house.Bounds();
    printf("    bounds x %g..%g  ->  %g..%g\n", before.X0, before.X1, after.X0, after.X1);
    render_ascii(scene, 40, 11);

    printf("\n== reflection ==\n");
    TypeInfo *t = scene[1].GetType();
    printf("    %s is a Shape: %d, a Rect: %d; fields:", t.Name, t.Is(typeinfo<Shape>()), t.Is(typeinfo<Rect>()));
    for (int i = 0; i < t.NFields; i++) printf(" %s", t.Fields[i].Name);
    printf("\n    json: %s\n", (char *) json(*(Circle *) scene[1]));

    double total = 0;
    for (ShapeP s in scene) total += s.Area();
    printf("\n    total area %.2f\n", total);

    delete scene;   /* virtual ~Shape: each shape's own destructor runs; the Group frees its children */
    return 0;
}
