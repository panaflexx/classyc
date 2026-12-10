/* Collections with constant churn: add and remove, size stays small. */
#include "bench.h"
#include "list.h"
#include "map.h"
#include "set.h"
int main() {
    double t0 = now_ms(); long n = 0;
    auto l = List<String>();
    for (int i = 0; i < 1000000; i++) {
        l.Add(f"entry-{i}");
        if (l.Count() > 64) l.RemoveAt(l.Count() - 64);
        n += (long) l.Get(l.Count() - 1).length();
    }
    auto m = Map<String, int>();
    for (int i = 0; i < 1000000; i++) {
        m[f"key-{i % 5000}-{i % 7}"] = i;
        if (i % 3 == 0) m.Remove(f"key-{(i / 3) % 5000}-{i % 7}");
    }
    auto s = Set<String>();
    for (int i = 0; i < 1000000; i++) {
        s.Add(f"member-{i % 4096}");
        if (i % 2 == 0) s.Remove(f"member-{(i + 2048) % 4096}");
    }
    n += (long) m.Count() + (long) s.Count();
    report("b2 churn list/map/set", now_ms() - t0, n);
    return 0;
}
