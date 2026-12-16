#include <stdio.h>
void boom() { throw new Exception("boom"); }
String mk() { String r = "made"; return r + "!"; }
int main() {
    String s = "start";
    try { String t = s + "x"; boom(); } catch (Exception e) { }
    printf("[%s]\n", s);
    return 0;
}
