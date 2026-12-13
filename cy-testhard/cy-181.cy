/* Test 181: Exceptions crossing class-value scopes (destroy across throw) */
#include <stdio.h>
#include <malloc.h>
class Rec { String A; String B; };
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }
int deep(int n) {
    Rec r; r.A = f"a{n}"; r.B = f"b{n}";
    if (n == 0) throw new RuntimeException("down");
    Rec copy = r;
    return deep(n - 1) + (int) copy.A.Length();
}
int main() {
    long h0 = 0;
    for (int i = 0; i < 2000; i++) {
        try { deep(5); } catch (RuntimeException e) {}
        if (i == 50) h0 = heap();
    }
    printf("growth %ld bytes over 1950 throws\n", (heap() - h0) > 0 ? 1L : 0L);
    return 0;
}
