#include <stdio.h>
class C { int v; int V { get { return v; } set { v = value; } } int Auto { get; set; } };
int main() {
    C c; c.V = 7;
    c.V++;                 /* statement: allowed? */
    ++c.V;
    printf("v=%d\n", c.v);
    int a = c.V++;
    return 0;
}
