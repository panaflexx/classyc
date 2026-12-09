/* Test 163: Copying move-only values and Events (errors expected) */
#include <stdio.h>
#include "list.h"
class Handle { int Fd; ~Handle() {} };
class Owner { Handle H; String N; };
class Pub { Event<void(int)> E; };
void take(Handle h) {}
int main() {
    Handle a;
    Handle b = a;
    Owner o1;
    Owner o2 = o1;
    take(a);
    auto l = List<int>();
    auto l2 = l;
    Pub p1;
    Pub p2 = p1;
    Func<void()> f = () => printf("%d\n", a.Fd);
    return 0;
}
