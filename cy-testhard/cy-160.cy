/* Test 160: Closures capturing closures, returned and stored in Lists */
#include <stdio.h>
#include "list.h"
Func<int(int)> adder(int k) { return (int x) => x + k; }
Func<int(int)> compose(Func<int(int)> f, Func<int(int)> g) { return (int x) => g(f(x)); }
int main() {
    auto fs = List<Func<int(int)>>();
    for (int i = 0; i < 10; i++) fs.Add(adder(i));
    Func<int(int)> c = fs.Get(1);
    for (int i = 2; i < 10; i++) c = compose(c, fs.Get(i));
    String label = "sum";
    Func<String(int)> show = (int v) => f"{label}={v}";
    printf("%s\n", show(c(0)));
    fs.Clear();
    printf("%d\n", c(100));
    return 0;
}
