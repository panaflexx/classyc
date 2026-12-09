/* Test 179: Global and static class values, initialized and reassigned */
#include <stdio.h>
class Cfg { String Name; int Level; };
Cfg g_cfg;
Cfg g_list[3];
Cfg *current() { static Cfg c; if (c.Level == 0) { c.Name = "static"; c.Level = 1; } return &c; }
void set(int i, const char *n) { Cfg t; t.Name = n; t.Level = i; g_list[i] = t; g_cfg = g_list[i]; }
int main() {
    for (int r = 0; r < 1000; r++) set(r % 3, r % 2 ? "odd" : "even");
    Cfg *s = current();
    s.Level++;
    printf("%s %d %s %s %d\n", g_cfg.Name, g_cfg.Level, g_list[0].Name, current().Name, current().Level);
    return 0;
}
