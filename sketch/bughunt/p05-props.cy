#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class C {
    int gets; int sets; int v;
    int V { get { gets++; return v; } set { sets++; v = value; } }
    String Name { get; set; }
    int Auto { get; set; }
};
C *pick(C *c, int *n) { (*n)++; return c; }
int main() {
    C c;
    c.V = 1; c.gets = 0; c.sets = 0;
    c.V += 5;
    check(c.v == 6, "+= on property");
    check(c.gets == 1 && c.sets == 1, f"+= does one get one set (g={c.gets} s={c.sets})");
    c.gets = 0; c.sets = 0;
    c.V++;
    check(c.v == 7 && c.gets == 1 && c.sets == 1, f"++ on property (g={c.gets} s={c.sets})");
    c.gets = 0; c.sets = 0;
    int old = c.V++;
    check(old == 7 && c.v == 8, f"postfix value old={old}");
    int nw = ++c.V;
    check(nw == 9, f"prefix value {nw}");
    c.Name = "a";
    c.Name += "b";
    check(c.Name == "ab", "String auto-prop +=");
    int n = 0;
    pick(&c, &n).V += 1;
    check(n == 1, f"receiver evaluated once for compound prop ({n})");
    int x = (c.Auto = 4) + 1;
    check(x == 5 && c.Auto == 4, "assignment to property is an expression");
    C *pc = &c;
    pc->V *= 2;
    check(c.v == 20, f"-> property *= ({c.v})");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
