#include <stdio.h>
int main() {
    String u = "Schöne Grüße";
    String v = u;
    String r = u.Replace(7, 5, "Welt");
    printf("r=[%s] u=[%s] v=[%s]\n", r, u, v);
    String w = "hello world";
    String x = w.Replace(0, 5, "HI");
    printf("x=[%s] w=[%s]\n", x, w);
    String lit = "abc";
    String y = lit.Replace(0, 1, "Z");
    printf("y=[%s] lit=[%s] again=[%s]\n", y, lit, (String) "abc");
    return 0;
}
