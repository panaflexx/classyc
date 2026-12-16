#include <stdio.h>
#include "list.h"
class C { int N() { return 3; } };
int main() {
    auto l = List<int>(); l.Add(1);
    C c;
    int a = l.Count != 3;
    int b = c.N == 3;
    int d = c.N + 1;
    printf("%d %d %d\n", a, b, d);
    return 0;
}
