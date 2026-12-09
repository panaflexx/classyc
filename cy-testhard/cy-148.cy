/* Test 148: Abstract class instantiation and missing override (errors expected) */
#include <stdio.h>
abstract class Shape { abstract double Area(); abstract double Perim(); };
class Sq : Shape { double S; override double Area() { return S * S; } };
class Bad : Shape { double Area() { return 1; } override double Perim() { return 2; } };
int main() {
    Shape *s = new Shape();
    Sq *q = new Sq();
    Shape v;
    printf("%f\n", q.Area());
    return 0;
}
