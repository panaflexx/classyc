/* Test 161: Set and Map of Strings under heavy churn.
   Both get identical Add/Remove sequences; the right answer is 171 for both
   (k106 survives in the Set when Set.Remove repoints the wrong slot). */
#include <stdio.h>
#include "map.h"
#include "set.h"
int main() {
    auto s = Set<String>();
    auto m = Map<String, String>();
    for (int i = 0; i < 5000; i++) {
        String k = f"k{i % 257}";
        s.Add(k);
        m[k] = f"v{i}";
        if (i % 3 == 0) { s.Remove(k); m.Remove(k); }
    }
    printf("%d %d %d %d\n", (int) s.Count(), (int) m.Count(), s.Contains("k1"), s.Contains("k106"));
    if (s.Count() != 171 || m.Count() != 171 || s.Contains("k106")) { printf("WRONG\n"); return 1; }
    int n = 0;
    for (auto k in m.Keys()) n += (int) m[k].length();
    printf("%d\n", n > 0);
    return 0;
}
