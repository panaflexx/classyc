#include <stdio.h>
interface Shape { double area(); }
class Circle impl Shape { double r; Circle(double r) { this.r = r; } double area() { return this.r; } };
int main () {
  Any<Shape>* a = any<Shape>(new Circle(2.0));
  printf ("%g\n", a->area ());
  delete a;
  return 0;
}
