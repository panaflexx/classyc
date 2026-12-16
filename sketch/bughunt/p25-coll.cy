#include <stdio.h>
#include "list.h"
#include "map.h"
#include "set.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
int main() {
    auto m = Map<String, int>();
    for (int i = 0; i < 100; i++) m[f"k{i}"] = i;
    for (int i = 0; i < 100; i += 2) m.Remove(f"k{i}");
    check(m.Count() == 50, f"Map Remove count {m.Count()}");
    int ok = 1;
    for (int i = 0; i < 100; i++) {
        int has = m.ContainsKey(f"k{i}");
        if (has != (i % 2)) ok = 0;
        if (has && m[f"k{i}"] != i) ok = 0;
    }
    check(ok, "lookups after Remove");
    int order = 1, prev = -1;
    for (auto k, v in m) { if (v <= prev) order = 0; prev = v; }
    check(order, "insertion order after Remove");
    m["k0"] = 1000;
    check(m.KeyAt(m.Count() - 1) == "k0", f"re-added key goes last: {m.KeyAt(m.Count() - 1)}");
    for (int i = 0; i < 2000; i++) m[f"x{i}"] = i;
    for (int i = 0; i < 2000; i++) m.Remove(f"x{i}");
    check(m.Count() == 51 && m["k0"] == 1000 && m["k99"] == 99, f"churn: {m.Count()}");
    auto s = Set<int>();
    for (int i = 0; i < 10; i++) s.Add(i % 4);
    check(s.Count() == 4, "Set dedupe");
    auto t = Set<int>(); t.Add(2); t.Add(3); t.Add(7);
    auto u = s.Union(&t); auto in = s.Intersect(&t); auto d = s.Difference(&t);
    check(u.Count() == 5 && in.Count() == 2 && d.Count() == 2, f"set ops {u.Count()} {in.Count()} {d.Count()}");
    check(in.IsSubsetOf(&s) && !t.IsSubsetOf(&s), "IsSubsetOf");
    s.Remove(0); s.Remove(99);
    check(s.Count() == 3 && !s.Contains(0), "Set Remove");
    auto l = List<int>();
    for (int i = 0; i < 10; i++) l.Add(i);
    l.Remove(3); l.RemoveAt(0); l.Insert(0, 100);
    check(l.Count() == 9 && l[0] == 100 && l[3] == 4, f"List edits {l[0]} {l[3]}");
    auto sl = l.Slice(2, 3);
    check(sl.Count() == 3 && sl[0] == 2, f"Slice {sl.Count()} {sl[0]}");
    auto tk = l.Take(100); auto sk = l.Skip(100);
    check(tk.Count() == 9 && sk.Count() == 0, "Take/Skip past end");
    l.Reverse();
    check(l[0] == 9 && l[8] == 100, "Reverse in place");
    auto ds = List<int>(); ds.Add(3); ds.Add(1); ds.Add(3); ds.Add(2); ds.Add(1);
    auto dd = ds.Distinct();
    check(dd.Count() == 3 && dd[0] == 3 && dd[1] == 1, "Distinct keeps first order");
    check(ds.LastIndexOf(1) == 4 && ds.IndexOf(9) == -1, "LastIndexOf/IndexOf");
    auto ls = List<String>(); ls.Add("b"); ls.Add("a"); ls.Add("c");
    ls.Sort((String x, String y) => x < y ? -1 : x > y ? 1 : 0);
    check(ls.Join("") == "abc", "sort strings");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
