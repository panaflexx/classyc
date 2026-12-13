/* Test 177: Recursion passing and returning class values */
#include <stdio.h>
class Acc { String Path; int Depth; };
Acc descend(Acc a, int n) {
    if (n == 0) return a;
    Acc b = a;
    b.Path = b.Path + "/" + f"{n}";
    b.Depth++;
    return descend(b, n - 1);
}
Acc fib(int n) {
    Acc r;
    if (n < 2) { r.Path = "x"; r.Depth = n; return r; }
    Acc a = fib(n - 1), b = fib(n - 2);
    r.Depth = a.Depth + b.Depth;
    r.Path = a.Depth > 50 ? "big" : a.Path;
    return r;
}
int main() {
    Acc root; root.Path = "";
    Acc leaf = descend(root, 30);
    printf("%d %d %s\n", leaf.Depth, (int) leaf.Path.Length(), fib(20).Path);
    printf("%d\n", fib(22).Depth);
    return 0;
}
