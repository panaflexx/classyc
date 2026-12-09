/* Test 167: move applied to odd expressions (errors or sane behavior, no crash) */
#include <stdio.h>
class P { String Name; };
class Holder { P Inner; P Arr[3]; };
P mk() { P p; p.Name = "m"; return p; }
int main() {
    Holder h;
    h.Inner.Name = "inner";
    P *ptr = &h.Inner;
    P a = move h.Inner;
    P b = move *ptr;
    P c = move h.Arr[1];
    P d = move mk();
    int i = 5;
    int j = move i;
    P e = move (move a);
    printf("%s %s %d\n", b.Name, e.Name, j);
    return 0;
}
