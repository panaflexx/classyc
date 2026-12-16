#include <stdio.h>
class Inner { int A; String S; };
int main() {
    Inner i; i.A = -5; i.S = "";
    String js = json(i);
    Inner a = (Inner) json(js);
    printf("bind var ok A=%d\n", a.A);
    try { Inner b = (Inner) json(json(i)); printf("bind nested ok A=%d\n", b.A); }
    catch (Exception e) { printf("bind nested: %s\n", e.Message); }
    return 0;
}
