#include <stdio.h>
class Inner { int A; String S; };
enum Color { red, green, blue };
int main() {
    Inner i; i.A = -5; i.S = "";
    printf("[%s]\n", json(i));
    Inner n; n.A = 1;
    printf("[%s]\n", json(n));
    Color c = blue;
    String nm = c.nameof(); printf("nameof [%s] eq=%d streq=%d\n", c.nameof(), c.nameof() == "blue", nm == "blue");
    String e = "" ?? "z";
    printf("coalesce empty -> [%s]\n", e);
    String lit = "";
    String e2 = lit ?? "z";
    printf("coalesce empty var -> [%s]\n", e2);
    return 0;
}
