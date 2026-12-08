/* oop-1c-dispatch-bench.cy — interface dispatch cost through Ref<I> and Any<I>*.
 * Prints the checksum and elapsed seconds for N calls of each kind; compare
 * builds (1c removes the per-class forwarding thunk from each call).
 *   ./bin/classyc -I include -O2 sketch/oop-1c-dispatch-bench.cy -eg
 */
#include <stdio.h>
#include <time.h>
interface Shape { double area(); }
class Circle { double r; Circle(double r){this.r=r;} double area(){return 3.0*r*r;} };
class Sq     { double s; Sq(double s){this.s=s;}     double area(){return s*s;} };

static double secs(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }

int main() {
    long n = 50000000;
    Circle c = Circle(1.0);
    Sq q = Sq(2.0);
    Ref<Shape> rs[2];
    rs[0] = &c; rs[1] = &q;
    double sum = 0, t0 = secs();
    for (long i = 0; i < n; i++) sum += rs[i & 1].area();
    double t1 = secs();
    Any<Shape>* hs[2];
    hs[0] = any<Shape>(new Circle(1.0)); hs[1] = any<Shape>(new Sq(2.0));
    double sum2 = 0, t2 = secs();
    for (long i = 0; i < n; i++) sum2 += hs[i & 1]->area();
    double t3 = secs();
    printf("ref: sum=%.0f %.3fs   any: sum=%.0f %.3fs\n", sum, t1 - t0, sum2, t3 - t2);
    return (sum == 3.5 * n && sum2 == 3.5 * n) ? 0 : 1;
}
