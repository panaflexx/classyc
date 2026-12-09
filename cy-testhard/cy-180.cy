/* Test 180: Runtime guards inside lambdas, LINQ and try */
#include <stdio.h>
#include "list.h"
int main() {
    auto xs = List<int>();
    for (int i = -3; i < 4; i++) xs.Add(i);
    int caught = 0;
    try {
        auto inv = xs.Map((int x) => 100 / x);
        printf("not reached %d\n", (int) inv.Count());
    } catch (ArithmeticException e) { caught++; printf("div: %s\n", e.Message); }
    try {
        List<int> *lp = &xs;
        Func<int(int)> at = (int i) => lp.Get(i);
        printf("%d\n", at(2));
        at(10);
    } catch (OutOfBoundsException e) { caught++; printf("oob\n"); }
    try {
        int *p = NULL;
        Func<int()> deref = () => *p;
        deref();
    } catch (NullException e) { caught++; printf("null\n"); }
    printf("caught=%d\n", caught);
    return 0;
}
