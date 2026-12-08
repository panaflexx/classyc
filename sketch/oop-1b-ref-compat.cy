/* oop-1b-ref-compat.cy — `Ref` / `ref` stay ordinary names: a user generic
 * class Ref<T>, a function ref(), and `ref < a > (b)` comparisons.
 *   ./bin/classyc -I include sketch/oop-1b-ref-compat.cy -eg   -> exit 0
 */
#include <stdio.h>
interface Shape { double area(); }
class Ref<T> { T v; Ref(T v){this.v=v;} T get(){return v;} };   // user generic named Ref
int ref(int x) { return x + 1; }                                   // function named ref
int main() {
    int Shape2 = 3, ref2 = 1;
    auto r = Ref<int>(41);
    int a = ref(1), b = ref < Shape2 > (ref2);                     // comparisons, not ref<I>(...)
    printf("%d %d %d\n", r.get(), a, b);
    return (r.get() == 41 && a == 2 && b == 0) ? 0 : 1;
}
