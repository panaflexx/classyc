#include <stdio.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
#include "set.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { if (!ok) printf("  FAIL  %s\n", what); if (ok) passed++; else failed++; }
int live = 0;
class Res { int V; Res(int v) { V = v; live++; } ~Res() { live--; } };
int Bump(int v) { return v + 1000; }
int main() {
    srand(7);
    auto m = Map<String, int>();
    auto ref = List<String>();          /* insertion order model */
    auto s = Set<int>();
    auto sref = List<int>();
    for (int step = 0; step < 20000; step++) {
        int k = rand() % 300, op = rand() % 10;
        String key = f"k{k}";
        if (op < 6) {
            if (!m.Contains(key)) ref.Add(key);
            m.Set(key, k);
            if (s.Add(k)) sref.Add(k);
        } else {
            int r = m.Remove(key);
            int at = -1;
            for (int i = 0; i < ref.Count(); i++) if (ref[i] == key) at = i;
            if ((r == 1) != (at >= 0)) { check(0, f"remove result {key}"); break; }
            if (at >= 0) ref.RemoveAt(at);
            int sr = s.Remove(k), sat = sref.IndexOf(k);
            if ((sr == 1) != (sat >= 0)) { check(0, "set remove result"); break; }
            if (sat >= 0) sref.RemoveAt(sat);
        }
        if (step % 97 == 0) {
            int ok = m.Count() == ref.Count(), i = 0;
            for (auto kk, vv in m) { if (i >= ref.Count() || kk != ref[i] || vv != atoi(kk.Substr(1, 9))) ok = 0; i++; }
            ok = ok && i == ref.Count();
            for (int j = 0; j < ref.Count() && ok; j++) ok = m.KeyAt(j) == ref[j] && m.Get(ref[j]) == m.ValAt(j);
            check(ok, f"map order at step {step}");
            int si = 0, sok = s.Count() == sref.Count();
            for (auto x in s) { if (si >= sref.Count() || x != sref[si]) sok = 0; si++; }
            for (int j = 0; j < sref.Count() && sok; j++) sok = s.Get(j) == sref[j];
            check(sok, f"set order at step {step}");
            if (!ok || !sok) break;
        }
    }
    /* bulk methods, json, Keys after holes */
    auto m2 = Map<int, String>();
    for (int i = 0; i < 8; i++) m2.Set(i, f"v{i}");
    m2.Remove(2); m2.Remove(5); m2.Remove(7);
    check(json(m2) == "{\"0\":\"v0\",\"1\":\"v1\",\"3\":\"v3\",\"4\":\"v4\",\"6\":\"v6\"}", f"json: {json(m2)}");
    m2.Remove(0);
    auto ks = m2.Keys();
    check(ks.Count() == 4 && ks[0] == 1 && ks[3] == 6, "Keys() after holes");
    auto s2 = Set<int>(); for (int i = 0; i < 6; i++) s2.Add(i); s2.Remove(1); s2.Remove(4);
    check(json(s2) == "[0,2,3,5]", f"set json: {json(s2)}");
    check(s2.First() == 0 && s2.Last() == 5, "First/Last");
    s2.Remove(0);
    check(s2.First() == 2, "First after head removal");
    /* by-value class values with destructors */
    {
        auto rm = Map<int, Res>();
        for (int i = 0; i < 50; i++) rm.Set(i, Res(i));
        for (int i = 0; i < 50; i += 3) rm.Remove(i);
        check(live == 33, f"live after removes: {live}");
        for (int i = 100; i < 140; i++) rm.Set(i, Res(i));   /* forces compaction */
        int ord = 1, prev = -1;
        for (auto k, v in rm) { if (k <= prev || v.V != k) ord = 0; prev = k; }
        check(ord && rm.Count() == 73, "class values ordered after compaction");
    }
    check(live == 0, f"all Res destroyed: {live}");
    auto um = Map<int, int>();
    for (int i = 0; i < 6; i++) um.Set(i, i);
    um.Remove(0); um.Remove(2);
    um.AddOrUpdate(4, 0, Bump);
    check(um.Get(4) == 1004 && um.KeyAt(2) == 4 && um.ValAt(2) == 1004, "AddOrUpdate with holes before it");
    printf("%d passed, %d failed\n", passed, failed);
    return failed;
}
