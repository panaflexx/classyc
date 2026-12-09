/* Test 164: Generic class holding class values with Strings (copy/destroy) */
#include <stdio.h>
#include <malloc.h>
class Rec { String K; String V; };
class Slot<T> { T Val; int Has; void Set(T v) { Val = v; Has = 1; } T Get() { return Val; } };
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }
int main() {
    long h0 = 0;
    for (int i = 0; i < 20000; i++) {
        Slot<Rec> s;
        Rec r; r.K = f"k{i}"; r.V = f"v{i}";
        s.Set(r);
        Rec back = s.Get();
        if (i == 100) h0 = heap();
        if (i == 19999) printf("%s %s\n", back.K, s.Val.V);
    }
    printf("growth %s\n", heap() - h0 < 8192 ? "ok" : "LEAK");
    return 0;
}
