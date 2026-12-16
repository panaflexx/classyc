#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

Func<int(int)> adder(int n) { return (int x) => x + n; }
Func<String(String)> prefixer(String p) { return (String s) => p + s; }
int main() {
    auto add5 = adder(5);
    check(add5(1) == 6, "closure over param");
    auto pre = prefixer("pre-");
    String q = pre("x");
    check(q == "pre-x", "closure capturing String");
    String local = "L";
    auto f = (String s) => local + s;
    local = "changed";
    String one = "1"; check(f(one) == "L1", "captures are copies");
    auto fs = List<Func<int(int)>>();
    for (int i = 0; i < 3; i++) fs.Add((int x) => x * i);
    check(fs[2](10) == 20, "capture loop var per iteration");
    Func<int(int)> g = add5;
    check(g(0) == 5, "copy Func");
    auto compose = (int x) => add5(add5(x));
    check(compose(0) == 10, "lambda calling captured Func");
    String big = "";
    for (int i = 0; i < 100; i++) { auto h = prefixer(f"{i}"); big = h(big); }
    check(big.Length() > 100, "many closures in loop");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
