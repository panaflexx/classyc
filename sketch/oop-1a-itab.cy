/* oop-1a-itab.cy — OOP stage 1a: Any<I>* handles share one static itable
 * per (interface, class); a handle is two words.  Expect exit 0 in every mode:
 *   ./bin/classyc -I include sketch/oop-1a-itab.cy -eg   (also -ei / -el / classyc-aot.sh)
 */
#include <stdio.h>
interface Shape { double area(); String name(); void grow(double k); }
int dtors = 0;
class Circle { double r; Circle(double r){this.r=r;} double area(){return 3.0*r*r;} String name(){return "circle";} void grow(double k){r*=k;} ~Circle(){dtors++;} };
class Sq     { double s; Sq(double s){this.s=s;} double area(){return s*s;} String name(){return "sq";} void grow(double k){s*=k;} ~Sq(){dtors++;} };
int main() {
    Any<Shape>* a = any<Shape>(new Circle(1.0));
    Any<Shape>* b = any<Shape>(new Sq(2.0));
    Any<Shape>* c = any<Shape>(new Circle(2.0));
    printf("sizeof handle=%zu shared itab=%d distinct=%d\n", sizeof(*a),
           a->itab == c->itab, a->itab != b->itab);
    a->grow(2.0);
    printf("%s %.1f  %s %.1f\n", a->name(), a->area(), b->name(), b->area());
    delete a; delete b; delete c;
    printf("dtors=%d\n", dtors);
    return dtors == 3 ? 0 : 1;
}
