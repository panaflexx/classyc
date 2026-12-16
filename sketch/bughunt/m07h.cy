#include <stdio.h>
#include "list.h"
void boom() { throw new Exception("boom"); }
class V { String S; };
String g_s;
String grab(String a) { String r = a + "#"; boom(); return r; }
String grab2(String a) { String r = a + "#"; return r; }
int main() {
    String base = "b";
    g_s = base + "4";
    return 0;
}
