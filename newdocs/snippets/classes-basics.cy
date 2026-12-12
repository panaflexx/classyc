/* Plain classes: fields, constructors, methods, properties, values and pointers. */
#include <stdio.h>

class Point {
    double X, Y;
    Point(double x, double y) { X = x; Y = y; }
    double Dot(Point o) { return X * o.X + Y * o.Y; }   /* a method may take its own class by value */
    Point Scaled(double k) { return Point(X * k, Y * k); }
    String ToString() { return f"({X}, {Y})"; }
};

class Temperature {
    double celsius;
    double Fahrenheit {                                   /* a property: get / set */
        get { return celsius * 9 / 5 + 32; }
        set { celsius = (value - 32) * 5 / 9; }
    }
    int Samples { get; set; } = 0;                        /* auto-property with an initializer */
    String Site { get; }                                  /* settable only in a constructor */
    double Kelvin => celsius + 273.15;                    /* read-only, expression-bodied */
    Temperature(String site) { Site = site; }
};

int main() {
    /* by value, on the stack: no new, nothing to delete */
    Point p = Point(3, 4);
    Point q = p.Scaled(2);
    printf("p=%s q=%s p.q=%g\n", p.ToString(), q.ToString(), p.Dot(q));

    /* by pointer: new / delete; members use '.' (-> also works) */
    Temperature *t = new Temperature("roof");
    defer delete t;                                       /* runs when main's scope exits */
    t.Fahrenheit = 212;
    t.Samples++;
    printf("%s: %g C = %g F = %g K, samples %d\n", t.Site, t.celsius, t.Fahrenheit, t.Kelvin, t->Samples);

    /* object initializer: the constructor runs, then the designators */
    Point *z = new Point(0, 0) { .Y = 9 };
    printf("z = %s\n", z.ToString());
    delete z;

    /* designators name fields (not properties) */
    Temperature *w = new Temperature("cellar") { .celsius = 10 };
    printf("%s samples %d, %g C\n", w.Site, w.Samples, w.celsius);
    delete w;
    return 0;
}
