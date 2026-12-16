#include <stdio.h>
class P { int X; };
class Q { int X; String ToString() { return f"Q{X}"; } };
int main() {
    P p; Q q; q.X = 7; int n = 42; double dv = 1.5; int arr[3];
    String a = (String) &p;
    String b = (String) &q;
    String c = (String) n;
    String d = (String) dv;
    String e = (String) arr;
    String f = (String) (void *) &p;
    printf("b=[%s]\n", b); printf("c=%p d=%p\n", (void *) c, (void *) d);
    return 0;
}
