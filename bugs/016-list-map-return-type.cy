/* bugs/016-list-map-return-type.cy
 *
 * List<T>.Map with a lambda whose body has a different type (double on a
 * List<int>) gives garbage: every element is the same unrelated number, at
 * -O0 and -O2.  A Func<int(int)> with the same lambda is rejected ("function
 * does not match"), so Map should either convert to T or reject it.
 *
 * Expected output: 1 2 3.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/check.c: a typed lambda passed as a function pointer
 * casts its returns to the pointer's return type; function types with
 * different return types are no longer compatible, so a named double (*)(int)
 * passed as int (*)(int) draws a warning).
 */
#include <stdio.h>
#include "list.h"

int main() {
    auto xs = List<int>(); xs.Add(2); xs.Add(4); xs.Add(6);
    auto a = xs.Map((int x) => x * 0.5);
    printf("%d %d %d (want 1 2 3)\n", a[0], a[1], a[2]);
    return a[0] == 1 && a[1] == 2 && a[2] == 3 ? 0 : 1;
}
