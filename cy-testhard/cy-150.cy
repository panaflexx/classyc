/* Test 150: Exceptions thrown through destructors-on-scope and nested try */
#include <stdio.h>
class Guard { String N; Guard(String n) { N = n; } ~Guard() { printf("~%s\n", N); } };
class MyEx : Exception { int Code; MyEx(String m, int c) : base(m) { Code = c; } };
int depth(int n) {
    if (n == 0) throw new MyEx("bottom", 42);
    return depth(n - 1) + 1;
}
int main() {
    for (int round = 0; round < 3; round++) {
        try {
            try {
                depth(10);
            } catch (KeyException e) {
                printf("wrong\n");
            } finally {
                printf("inner finally %d\n", round);
            }
        } catch (MyEx e) {
            printf("caught %s %d at %d\n", e.Message, e.Code, e.Line > 0);
        }
    }
    try { throw new MyEx("rethrown", 1); }
    catch (MyEx e) {
        try { throw; } catch (Exception e2) { printf("again %s\n", e2.Message); }
    }
    return 0;
}
