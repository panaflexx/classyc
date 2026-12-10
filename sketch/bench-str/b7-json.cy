/* b7: dict / JSON round trip.  Build JSON text, parse it, bind each record
   into a class, pull Strings out of the dict into a List and Map keys, delete
   the dict, then serialize everything back with .json().  check = bad count
   (Strings that no longer read back correctly) * 1e9 + total bytes. */
#include <stdio.h>
#include <string.h>
#include "bench.h"
#include "list.h"
#include "map.h"
class Rec { int id; String name; String city; String email; };
long bad = 0;
void expect(String s, const char *pfx, int i) {
    char buf[64];
    snprintf(buf, sizeof buf, "%s%d", pfx, i);
    if (s == 0 || strcmp((char *) s, buf) != 0) bad++;
}
String chunk(int from, int n) {
    String t = "[";
    for (int i = from; i < from + n; i++) {
        if (i > from) t = t + ",";
        t = t + f"{{\"id\":{i},\"name\":\"n{i}\",\"city\":\"c{i % 97}\",\"email\":\"e{i}\"}}";
    }
    return t + "]";
}
int main() {
    double t0 = now_ms();
    long bytes = 0;
    auto recs = List<Rec>();
    auto names = List<String>();
    auto byEmail = Map<String, int>();
    for (int round = 0; round < 50; round++) {
        String text = chunk(round * 2000, 2000);
        dict d = json((char *) text);
        for (auto i, rec in d) {
            Rec r = (Rec)? rec;
            String nm = rec["name"];
            String em = rec["email"];
            names.Add(nm);
            byEmail[em] = r.id;
            recs.Add(r);
        }
        delete d;                       /* everything above must survive this */
        if (recs.Count() > 40000) for (int k = 0; k < 2000; k++) recs.RemoveAt(0);
    }
    /* serialize back */
    for (int i = 0; i < recs.Count(); i += 4) {
        Rec r = recs.Get(i);
        dict o = { "id": r.id, "name": r.name, "city": r.city, "email": r.email };
        String js = o.json();
        bytes += js.length();
        delete o;
    }
    int base = 100000 - recs.Count();
    for (int i = 0; i < recs.Count(); i++) {
        Rec r = recs.Get(i);
        expect(r.name, "n", base + i); expect(r.email, "e", base + i);
        if (r.id != base + i) bad++;
    }
    for (int i = 0; i < names.Count(); i++) expect(names.Get(i), "n", i);
    for (int i = 0; i < 100000; i += 7) if (byEmail[f"e{i}"] != i) bad++;
    report("b7 json parse/bind/serialize", now_ms() - t0, bad * 1000000000L + bytes);
    return 0;
}
