/* Test 175: Class values with defer, early return and break in loops */
#include <stdio.h>
#include <malloc.h>
class Rec { String A; String B; };
Rec mk(int i) { Rec r; r.A = f"a{i}"; r.B = f"b{i}"; return r; }
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }
int work(int n) {
    Rec r = mk(n);
    defer printf("");
    for (int i = 0; i < 10; i++) {
        Rec t = r;
        if (i == n % 10) { Rec u = t; return (int) u.A.length() + i; }
        if (i == 7) break;
        Rec v = mk(i);
        if (i % 2) continue;
    }
    Rec w = move r;
    return (int) w.B.length();
}
int main() {
    int s = 0;
    long h0 = 0;
    for (int n = 0; n < 20000; n++) { s += work(n); if (n == 100) h0 = heap(); }
    printf("%d %s\n", s, heap() - h0 < 8192 ? "ok" : "LEAK");
    return 0;
}
