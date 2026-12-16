#include <stdio.h>
class Inner { int A; String S; };
int main() {
    Inner i; i.A = 1; i.S = "";
    String js = json(i);
    printf("[%s] len=%d\n", js, js.Length());
    String lit = "{\"A\":1,\"S\":\"\"}";
    printf("same as literal: %d\n", js == lit);
    try { Inner a = (Inner) json(lit); printf("literal ok\n"); } catch (Exception e) { printf("literal: %s\n", e.Message); }
    try { Inner a = (Inner) json(js); printf("var ok\n"); } catch (Exception e) { printf("var: %s\n", e.Message); }
    return 0;
}
