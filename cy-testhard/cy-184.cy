/* Test 184: -Wcopy-relevant shapes: copies from fields, globals, ?:, for-in */
#include <stdio.h>
#include "list.h"
class Rec { String Name; };
Rec g;
Rec mk(int i) { Rec r; r.Name = f"r{i}"; return r; }
class Box { Rec Inner; };
int main(int argc, char **argv) {
    g = mk(0);
    Box b; b.Inner = mk(1);
    Rec a = b.Inner;
    Rec c = g;
    auto l = List<Rec>();
    for (int i = 0; i < 5; i++) l.Add(mk(i));
    int total = 0;
    for (auto x in l) { Rec y = x; total += (int) y.Name.length(); }
    Rec *pick = argc > 5 ? &a : &c;
    Rec d = *pick;
    printf("%s %s %s %d\n", a.Name, c.Name, d.Name, total);
    return 0;
}
