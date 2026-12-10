/* String arena stress: Strings held by heap objects, by a field and a
   collection at once, and by locals while sweeps run.  Prints "bad 0". */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"
class Rec { String Name; int Id; };
int bad = 0;
void expect(String s, int i, const char *pfx) {
    char buf[64];
    snprintf(buf, sizeof buf, "%s%d", pfx, i);
    if (strcmp((char *) s, buf) != 0) bad++;
}
void fill(List<String> *dst, int base) {
    for (int i = 0; i < 1000; i++) dst->Add(f"h{base + i}");
}
int main() {
    List<Rec*> heap = List<Rec*>();
    auto names = List<String>();
    auto byName = Map<String, int>();
    for (int i = 0; i < 20000; i++) {
        Rec *r = new Rec();
        r.Name = f"r{i}";
        r.Id = i;
        heap.Add(r);
        names.Add(r.Name);              /* field and list share it */
        byName[r.Name] = i;             /* and a map key */
    }
    String held = f"held{7}";           /* a local across many sweeps */
    auto churn = List<String>();
    for (int k = 0; k < 200; k++) {
        fill(&churn, k * 1000);
        while (churn.Count() > 500) churn.RemoveAt(0);
    }
    for (int i = 0; i < 20000; i += 3) {   /* drop a third of the objects */
        Rec *r = heap.Get(i);
        r.Name = f"x{i}";
        heap.Set(i, r);
    }
    for (int k = 0; k < 200; k++) {
        fill(&churn, k * 1000);
        while (churn.Count() > 500) churn.RemoveAt(0);
    }
    for (int i = 0; i < 20000; i++) {
        expect(heap.Get(i).Name, i, i % 3 == 0 ? "x" : "r");
        expect(names.Get(i), i, "r");
        if (byName[f"r{i}"] != i) bad++;
    }
    for (int i = 0; i < churn.Count(); i++) expect(churn.Get(i), 199500 + i, "h");
    expect(held, 7, "held");
    printf("bad %d\n", bad);
    return bad != 0;
}
