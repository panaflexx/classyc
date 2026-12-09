/* Test 176: Class values across switch fallthrough and nested blocks */
#include <stdio.h>
class Rec { String Name; int K; };
Rec mk(int k) { Rec r; r.Name = f"r{k}"; r.K = k; return r; }
String classify(int k) {
    Rec base = mk(k);
    String out = "";
    switch (k % 4) {
    case 0: { Rec a = base; out = out + a.Name; }
    case 1: { Rec b = mk(k + 100); out = out + b.Name; break; }
    case 2: { Rec c = move base; out = out + c.Name + "!"; return out; }
    default: { out = out + "d"; }
    }
    return out + base.Name;
}
int main() {
    for (int k = 0; k < 8; k++) printf("%s ", classify(k));
    printf("\n");
    return 0;
}
