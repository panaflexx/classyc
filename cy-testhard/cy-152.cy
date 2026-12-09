/* Test 152: Ref<I> views over stack objects in a List */
#include <stdio.h>
#include "list.h"
interface Shape { double Area(); }
class Sq { double S; Sq(double s) { S = s; } double Area() { return S * S; } };
class Ci { double R; Ci(double r) { R = r; } double Area() { return 3 * R * R; } };
double sum(Ref<Shape> a, Ref<Shape> b) { return a.Area() + b.Area(); }
int main() {
    Sq s = Sq(2);
    Ci c = Ci(1);
    auto views = List<Ref<Shape>>();
    views.Add(&s); views.Add(&c); views.Add(&s);
    double t = 0;
    for (auto v in views) t += v.Area();
    printf("%.1f %.1f\n", t, sum(&s, &c));
    return 0;
}
