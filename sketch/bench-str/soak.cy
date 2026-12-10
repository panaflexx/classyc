/* soak: a server-style loop -- parse a JSON request, bind it, keep it in a
   bounded cache keyed by String, evict, answer with .json().  Prints live
   heap every 500k requests; it should stay flat. */
#include <stdio.h>
#include "bench.h"
#include "list.h"
#include "map.h"
class Req { int id; String user; String path; String body; };
int main() {
    double t0 = now_ms();
    auto cache = Map<String, Req>();
    auto order = List<String>();
    long bytes = 0;
    for (int i = 0; i < 3000000; i++) {
        String text = f"{{\"id\":{i},\"user\":\"u{i % 5000}\",\"path\":\"/a/{i % 37}\",\"body\":\"payload-{i}\"}}";
        dict d = json((char *) text);
        Req r = (Req)? d;
        delete d;
        String key = f"{r.user}{r.path}";
        if (!cache.Contains(key)) order.Add(key);
        cache[key] = r;
        if (order.Count() > 10000) { cache.Remove(order.Get(0)); order.RemoveAt(0); }
        dict o = { "id": r.id, "user": r.user, "ok": 1 };
        String out = o.json();
        bytes += out.length();
        delete o;
        if (i % 500000 == 0) { printf("  %7d req  live %6ld KB  %.0f ms\n", i, live_kb(), now_ms() - t0); fflush(stdout); }
    }
    report("soak 3M requests", now_ms() - t0, bytes);
    return 0;
}
