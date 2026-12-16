#include <stdio.h>
void boom() { throw new Exception("boom"); }
int main() {
    String s = "start";
    try { s = s + "x"; } catch (Exception e) { }
    printf("[%s]\n", s);
    try { boom(); } catch (Exception e) { }
    printf("[%s]\n", s);
    return 0;
}
