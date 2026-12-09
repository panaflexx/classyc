/* Test 166: Inheritance cycles and self-inheritance (errors expected) */
#include <stdio.h>
class Self : Self { int X; };
class Ping : Pong { virtual int F() { return 1; } };
class Pong : Ping { override int F() { return 2; } };
int main() {
    Ping *p = new Ping();
    printf("%d\n", p.F());
    return 0;
}
