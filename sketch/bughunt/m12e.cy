#include <stdio.h>
class Esc { String S; };
class Inner { int A; String S; };
int main() {
    Esc e; e.S = "q\"uote\\back\nline\ttab";
    String js = json(e);
    printf("js=%s\n", js);
    Esc e2 = (Esc) json(js);
    printf("eq=%d [%s]\n", e2.S == e.S, e2.S);
    Inner i; i.A = -5; i.S = "";
    Inner i2 = (Inner) json(json(i));
    printf("A=%d\n", i2.A);
    return 0;
}
