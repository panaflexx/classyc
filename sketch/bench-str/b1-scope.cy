/* Pure scope arena: temporary Strings in tight loops and helpers. */
#include "bench.h"
String label(int i) { return f"item-{i}-" + "suffix"; }
int main() {
    double t0 = now_ms(); long n = 0;
    for (int i = 0; i < 2000000; i++) {
        String a = f"value {i}";
        String b = a + "/" + label(i);
        n += (long) b.length();
    }
    report("b1 scope temporaries", now_ms() - t0, n);
    return 0;
}
