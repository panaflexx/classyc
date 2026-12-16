#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"
#include "set.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Pt { int X; int Y; };
int main() {
    auto s = Set<String>();
    for (int i = 0; i < 1000; i++) s.Add(f"k{i % 100}");
    check(s.Count() == 100, f"Set dedup ({s.Count()})");
    s.Remove("k5");
    check(!s.Contains("k5") && s.Count() == 99, "Set remove");
    auto m = Map<String, int>();
    for (int i = 0; i < 2000; i++) m[f"k{i}"] = i;
    for (int i = 0; i < 2000; i += 3) m.Remove(f"k{i}");
    int sum = 0, cnt = 0;
    for (auto k, v in m) { sum += v; cnt++; }
    check(cnt == m.Count() && cnt == 1333, f"Map iterate after removes ({cnt})");
    for (int i = 0; i < 2000; i += 3) m[f"k{i}"] = -1;
    check(m.Count() == 2000, "reinsert after remove (tombstones)");
    auto l = List<int>();
    for (int i = 0; i < 10; i++) l.Add(10 - i);
    l.Sort((int a, int b) => a - b);
    check(l[0] == 1 && l[9] == 10, "sort");
    l.Insert(0, 99);
    check(l[0] == 99 && l.Count() == 11, "insert at 0");
    l.RemoveAt(l.Count() - 1);
    check(l.Count() == 10 && l[9] == 9, "remove last");
    auto pts = List<Pt>();
    Pt p; p.X = 1; p.Y = 2; pts.Add(p);
    pts[0].X = 5;
    check(pts[0].X == 5 && p.X == 1, "struct-like class element mutation");
    auto ms = Map<int, List<String>>();
    ms[1] = List<String>();
    ms[1].Add("a");
    auto copy = ms[1].Copy();
    copy.Add("b");
    check(ms[1].Count() == 1, f"copy of map value is independent ({ms[1].Count()})");
    auto lm = List<Map<String, int>>();
    lm.Add(Map<String, int>());
    lm[0]["x"] = 1;
    check(lm[0]["x"] == 1, "List<Map>");
    int threw = 0;
    try { l.RemoveAt(100); } catch (Exception e) { threw = 1; }
    check(threw, "RemoveAt out of range throws");
    threw = 0;
    try { auto e = List<int>(); e.First(); } catch (Exception e2) { threw = 1; }
    check(threw, "First on empty throws");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
