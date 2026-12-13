/* bugs/045-map-remove-breaks-order.cy
 *
 * Map and Set iterate in insertion order (04-collections: `for (auto k, v
 * in ages) ... // insertion order`; map.h's header says the same), but
 * Remove swaps the last entry into the removed one's place: after
 * inserting k0..k5 and removing k1, iteration (and KeyAt) gives
 * k0 k5 k2 k3 k4.  Set<T> is the same (0 5 2 3 4).
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (include/map.h, include/set.h, src/gen.c, src/midopt.c,
 * include/cyreflect.h): Remove leaves a hole, as CPython's compact dict
 * does, so order is kept and Remove stays O(1); compact() squeezes holes
 * out before positional access / for-in and when the arrays fill up.
 */
#include <stdio.h>
#include "map.h"
#include "set.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int main() {
    auto m = Map<String, int>();
    for (int i = 0; i < 6; i++) m[f"k{i}"] = i;
    m.Remove("k1");
    String seen = "";
    for (auto k, v in m) seen += k;
    check(seen == "k0k2k3k4k5", f"Map order after Remove: {seen}");
    check(m.KeyAt(1) == "k2", "KeyAt after Remove");

    auto s = Set<int>();
    for (int i = 0; i < 6; i++) s.Add(i);
    s.Remove(1);
    String st = "";
    for (int v in s) st += v;
    check(st == "02345", f"Set order after Remove: {st}");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
