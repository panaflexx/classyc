/* t3: throws through scopes holding Strings, while adding to collections;
   catches that keep the String.  Prints bad count and live heap growth. */
#include <stdio.h>
#include <string.h>
#include "bench.h"
#include "list.h"
#include "map.h"
class Fail : Exception { Fail(String m) : base(m) { } };
void deep(List<String> *out, int i, int depth) {
    String local = f"d{i}-{depth}";
    if (depth == 0) {
        out->Add(local);
        if (i % 3 == 0) throw new Fail(f"why{i}");
        return;
    }
    String other = local + "x";
    deep(out, i, depth - 1);
}
int main() {
    double t0 = now_ms();
    long live0 = live_kb(), bad = 0;
    auto kept = List<String>();
    auto whys = Map<String, int>();
    for (int round = 0; round < 20; round++) {
        auto out = List<String>();
        for (int i = 0; i < 5000; i++) {
            try {
                deep(&out, i, 8);
            } catch (Fail e) {
                whys[e.Message] = i;
                String w = e.Message;
                kept.Add(w);

            }
        }
        for (int i = 0; i < out.Count(); i++) {
            char buf[32]; snprintf(buf, sizeof buf, "d%d-0", i);
            if (strcmp((char *) out.Get(i), buf) != 0) bad++;
        }
        if (kept.Count() > 10000) kept.Clear();
    }
    for (int i = 0; i < 5000; i += 3) if (whys[f"why{i}"] != i) bad++;
    for (int i = 0; i < kept.Count(); i++) if (strncmp((char *) kept.Get(i), "why", 3) != 0) bad++;
    printf("bad %ld, live delta %ld KB\n", bad, live_kb() - live0);
    report("t3 exceptions", now_ms() - t0, bad);
    return 0;
}
