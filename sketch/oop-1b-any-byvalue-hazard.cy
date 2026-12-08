/* oop-1b-any-byvalue-hazard.cy — why by-value Any<I> is now an error.
 * Before 1b this compiled; a default-declared `Any<Shape> v;` would run the
 * owning handle's destructor at scope exit and delete the wrapped object.
 * EXPECTED TO FAIL with "Any<Shape> cannot be held by value"; use Ref<Shape>.
 *   ./bin/classyc -I include sketch/oop-1b-any-byvalue-hazard.cy -eg
 */
#include <stdio.h>
interface Shape { double area(); }
int dtors = 0;
class Sq { double s; Sq(double s){this.s=s;} double area(){return s*s;} ~Sq(){dtors++;} };
double f(Any<Shape> v) { return v.area(); }
int main() {
    Sq *q = new Sq(3.0);
    Any<Shape>* h = any<Shape>(q);
    { Any<Shape> v = *h; printf("%.1f\n", f(v)); }
    printf("after block dtors=%d\n", dtors);
    delete h;
    printf("after delete dtors=%d\n", dtors);
    return 0;
}
