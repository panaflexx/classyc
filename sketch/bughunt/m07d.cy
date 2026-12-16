#include <stdio.h>
void boom() { throw new Exception("boom"); }
void f(String *out) { *out = *out + "x"; }
int main() {
    String s = "start";
    {
        s = s + "x";
        if (s.Length() > 0) { try { boom(); } catch (Exception e) { } }
    }
    printf("[%s]\n", s);
    return 0;
}
