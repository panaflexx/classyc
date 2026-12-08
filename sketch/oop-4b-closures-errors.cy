/* oop-4b-closures-errors.cy — EXPECTED TO FAIL compilation (5 errors):
 * assigning to a captured variable, capturing a by-value object whose class
 * has a destructor, capturing an array, capturing a function pointer, and a
 * capturing lambda stored where no Func is expected.
 *   ./bin/classyc -I include sketch/oop-4b-closures-errors.cy -eg
 */
#include "list.h"
typedef Func<int(int)> IntOp;
int add1(int x) { return x + 1; }
int main() {
    int n = 0;
    IntOp a = x => n += x;
    auto xs = List<int>();
    IntOp b = x => xs.Count() + x;
    int arr[3];
    IntOp c = x => arr[0] + x;
    int (*g)(int) = add1;
    IntOp d = x => g(x);
    int (*h)(int) = (int x) => x + n;
    return 0;
}
