/* Large long-lived collections, read many times. */
#include "bench.h"
#include "list.h"
#include "map.h"
int main() {
    double t0 = now_ms(); long n = 0;
    auto l = List<String>();
    for (int i = 0; i < 1000000; i++) l.Add(f"long-lived-string-{i}");
    auto m = Map<String, int>();
    for (int i = 0; i < 200000; i++) m[f"k{i}"] = i;
    double t1 = now_ms();
    for (int pass = 0; pass < 20; pass++)
        for (int i = 0; i < l.Count(); i++) n += (long) l.Get(i).length();
    for (int pass = 0; pass < 20; pass++)
        for (int i = 0; i < 200000; i += 7) n += (long) m[f"k{i}"];
    report("b3 big collections (build)", t1 - t0, l.Count());
    report("b3 big collections (read)", now_ms() - t1, n);
    return 0;
}
