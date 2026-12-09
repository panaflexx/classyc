/* Test 153: Bound methods and Func reassignment over many objects */
#include <stdio.h>
class Acc { int V; Acc(int v) { V = v; } int Get() { return V; } virtual int Twice() { return V * 2; } };
class Acc3 : Acc { Acc3(int v) : base(v) {} override int Twice() { return V * 3; } };
int main() {
    Acc *objs[3] = { new Acc(1), new Acc3(2), new Acc(3) };
    Func<int()> f;
    int s = 0;
    for (int r = 0; r < 300; r++) {
        Acc *o = objs[r % 3];
        if (r & 1) f = o.Get; else f = o.Twice;
        s += f();
    }
    Func<int()> empty;
    printf("%d %d\n", s, empty == 0);
    try { empty(); } catch (NullException e) { printf("null func\n"); }
    for (int i = 0; i < 3; i++) delete objs[i];
    return 0;
}
