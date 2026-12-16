#include <stdio.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
class C {
    int v; int sets;
    int V { get { return v; } set { v = value; sets++; } }
    String Name { get; set; }
    double D { get; set; }
};
int twice(int x) { return 2 * x; }
int main() {
    C c; c.V = 1; c.sets = 0;
    check(twice(c.V += 4) == 10 && c.v == 5 && c.sets == 1, "compound as an argument, setter once");
    int a, b; a = b = (c.V = 9);
    check(a == 9 && b == 9, "chained");
    if ((c.V -= 9) == 0) check(1, "in a condition"); else check(0, "in a condition");
    for (int i = 0; i < 3; c.V++) i++;
    check(c.v == 3, "for step stays a statement");
    String s = (c.Name = f"n{c.v}");
    check(s == "n3" && c.Name == "n3", "String property assignment value");
    for (int i = 0; i < 1000; i++) { String t = (c.Name = f"x{i}"); if (t != c.Name) { check(0, "loop"); break; } }
    check(c.Name == "x999", "String in a loop");
    double d = (c.D = 2.5) * 2;
    check(d == 5.0, "double property");
    C *p = &c;
    int o = p->V--;
    check(o == 3 && c.v == 2, "postfix through a pointer");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
