#include <stdio.h>
class Esc { String S; };
class Inner { int A; String S; };
int Deep(int n) {
    if (n == 0) { Inner bad = (Inner) json("{\"A\": 1}"); return bad.A; }
    return Deep(n - 1) + 1;
}
int Load() { Esc e; return Deep(2); }
int main() { Esc e; printf("%d\n", Load()); return 0; }
