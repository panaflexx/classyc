#include <stdio.h>
class V { String S; V() { } };
V mkv(String s) { V r; r.S = s; return r; }
int main() {
    String base = "b";
    String? o = "init"; V v; v.S = "init";
    for (int i = 0; i < 3; i++) { o = null; o = base; }
    printf("o=[%s] v=[%s]\n", o.Value, v.S);
    return 0;
}
