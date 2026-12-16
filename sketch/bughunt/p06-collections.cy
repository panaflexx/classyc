#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int main() {
    auto names = List<String>();
    for (int i = 0; i < 50; i++) names.Add(f"n{i}");
    check(names.Count() == 50 && names[49] == "n49", "List<String> grow");
    String first = names[0];
    names[0] = "changed";
    check(first == "n0", "copy from list survives element overwrite");
    auto m = Map<String, List<int>>();
    m["a"] = List<int>();
    m["a"].Add(1); m["a"].Add(2);
    check(m["a"].Count() == 2, "Map<String, List<int>> mutate in place");
    auto nested = List<List<int>>();
    nested.Add(List<int>());
    nested[0].Add(5);
    check(nested[0][0] == 5, "List<List<int>>");
    auto sm = Map<int, String>();
    for (int i = 0; i < 100; i++) sm[i] = f"v{i}";
    for (int i = 0; i < 100; i += 2) sm.Remove(i);
    check(sm.Count() == 50 && sm[51] == "v51", f"Map remove half ({sm.Count()})");
    int base = 10;
    auto added = List<int>();
    added.Add(1); added.Add(2);
    auto r = added.Map((int x) => x + base);
    check(r[0] == 11 && r[1] == 12, "lambda captures local");
    auto strs = names.Where((String s) => s.Length() == 2);
    check(strs.Count() == 9, f"Where on List<String> ({strs.Count()})");
    auto copy = names.Copy();
    copy[1] = "zz";
    check(names[1] == "n1", "Copy is deep");
    int total = 0;
    for (String s in names) total += s.Length();
    check(total == 7 + 9*2 + 40*3, f"for-in over List<String> ({total})");
    auto e = List<int>();
    check(e.Count() == 0 && e.IsEmpty(), "empty list");
    try { int z = e[0]; printf("%d\n", z); check(0, "oob should throw"); } catch (Exception ex) { check(1, "oob throws"); }
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
