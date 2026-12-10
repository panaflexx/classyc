/* Churn deep in recursion while large collections exist. */
#include "bench.h"
#include "list.h"
long dive(List<String> *l, int depth) {
    if (depth == 0) {
        long n = 0;
        for (int i = 0; i < 2000; i++) { l.Add(f"deep-{i}"); l.RemoveAt(l.Count() - 1); n++; }
        return n;
    }
    String here = f"frame-{depth}";
    return dive(l, depth - 1) + (long) here.length();
}
int main() {
    double t0 = now_ms(); long n = 0;
    auto keep = List<String>();
    for (int i = 0; i < 200000; i++) keep.Add(f"resident-{i}");
    auto l = List<String>();
    for (int r = 0; r < 200; r++) n += dive(&l, 3000);
    report("b5 deep recursion churn", now_ms() - t0, n + keep.Count());
    return 0;
}
