/* A helper stores into the caller's list (today: use-after-free). */
#include "bench.h"
#include "list.h"
String fill(List<String> *l, int i) { l.Add(f"value-number-{i}"); return f"r{i}"; }
int main() {
    double t0 = now_ms(); long n = 0;
    auto keep = List<String>();
    for (int i = 0; i < 200000; i++) { String r = fill(&keep, i); n += (long) r.length(); }
    int bad = 0;
    for (int i = 0; i < keep.Count(); i++) if (strcmp(keep.Get(i), f"value-number-{i}") != 0) bad++;
    for (int i = 0; i < 200000; i++) keep.RemoveAt(keep.Count() - 1);
    report("b6 helper stores", now_ms() - t0, bad);
    return 0;
}
