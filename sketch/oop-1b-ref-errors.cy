/* oop-1b-ref-errors.cy — diagnostics for Ref<I> / by-value Any<I>.
 * EXPECTED TO FAIL: errors on lines 5, 9 (Any<I> by value), 10 (class does
 * not satisfy I), 11 (handle viewed as another interface), 12 (int -> Ref).
 *   ./bin/classyc -I include sketch/oop-1b-ref-errors.cy -eg
 */
interface Shape { double area(); }
interface Named { char *name(); }
class Sq { double s; Sq(double s){this.s=s;} double area(){return s*s;} };
class Rock { int w; };
double f(Any<Shape> v) { return 0; }                 // E1 param by value
int main() {
    Sq *q = new Sq(2.0);
    Any<Shape>* h = any<Shape>(q);
    Any<Shape> v = *h;                                // E2 local by value
    Ref<Shape> bad = ref<Shape>(new Rock());          // E3 Rock lacks area()
    Ref<Named> n = ref<Named>(h);                     // E4 Any<Shape>* viewed as Named
    Ref<Shape> m = 42;                                // E5 not convertible
    return 0;
}
