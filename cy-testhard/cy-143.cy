/* Test 143: Func fields inside class values copied many times */
#include <stdio.h>
class Op { String Label; Func<int(int)> F; };
Op mk(int k) { Op o; o.Label = f"add{k}"; o.F = (int x) => x + k; return o; }
int main() {
    Op ops[4];
    for (int i = 0; i < 4; i++) ops[i] = mk(i);
    Op c = ops[2];
    Op d = c;
    int s = 0;
    for (int r = 0; r < 1000; r++) { Op t = ops[r % 4]; s += t.F(r); }
    printf("%s %d %d\n", d.Label, d.F(10), s);
    return 0;
}
