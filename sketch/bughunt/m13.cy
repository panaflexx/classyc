#include <stdio.h>
class Inner { int A; String S; };
void f() {
    int x = 1;
    x++;
    printf("x=%d\n", x);
    Inner bad = (Inner) json("{\"A\": 1}");
}
int main() {
    int y = 2;
    y++;
    f();
    return 0;
}
