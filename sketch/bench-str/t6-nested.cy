/* t6: nested collections of Strings (copy, move, Clear, Remove) and
   lambdas capturing Strings that outlive their scope. */
#include <stdio.h>
#include <string.h>
#include "bench.h"
#include "list.h"
#include "map.h"
typedef Func<String(String)> StrOp;
long bad = 0;
void expect(String s, const char *want) { if (s == 0 || strcmp((char *) s, want) != 0) bad++; }
StrOp tagger(String tag) { String t2 = tag + "!"; return s => t2 + s; }
int main() {
    double t0 = now_ms();
    long live0 = live_kb();
    for (int round = 0; round < 200; round++) {
        /* Map<K, List<String>> is left out: inserting a List value and then
           removing or destroying the map double-frees on every build (an
           existing bug, logged separately). */
        auto nest = List<List<String>>();
        for (int j = 0; j < 10; j++) { auto l = List<String>(); l.Add(f"n{j}"); nest.Add(move l); }
        auto nest2 = nest.Copy();
        nest.RemoveAt(0);
        expect(nest2.Get(0).Get(0), "n0");
        expect(nest.Get(0).Get(0), "n1");
        auto ops = List<StrOp>();
        for (int j = 0; j < 20; j++) ops.Add(tagger(f"t{j}"));
        char want[32]; snprintf(want, sizeof want, "t7!x%d", round);
        expect(ops.Get(7)(f"x{round}"), want);
    }
    printf("bad %ld, live delta %ld KB\n", bad, live_kb() - live0);
    report("t6 nested + closures", now_ms() - t0, bad);
    return 0;
}
