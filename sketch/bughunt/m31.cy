#include <stdio.h>
#include "list.h"
class C { String S; String P { get; set; } };
String g;
int main() {
    C c; c.S = "a"; c.P = "p";
    c.S += "b"; c.P += "q"; g += "G"; g += 1;
    C *pc = &c; pc->S += "!";
    auto l = List<String>(); l.Add("x"); l[0] += "y";
    String s = "s"; for (int i = 0; i < 3; i++) s += i;
    String t = "t"; String r = (t += "u");
    printf("%s %s %s %s %s %s %s\n", c.S, c.P, g, l[0], s, t, r);
    return 0;
}
