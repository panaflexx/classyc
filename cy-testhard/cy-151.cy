/* Test 151: Events: add/remove during fire, clear, lambdas with captures */
#include <stdio.h>
class Bus {
    Event<void(int)> On;
    int Total;
    void Add1(int v) { Total += v; }
};
Bus *g_bus;
void self_remove(int v) { g_bus.On -= self_remove; printf("self %d\n", v); }
int main() {
    Bus *b = new Bus();
    g_bus = b;
    String tag = "t";
    b.On += b.Add1;
    b.On += self_remove;
    b.On += (int v) => printf("%s%d\n", tag, v);
    b.On(1);
    b.On(2);
    b.On -= b.Add1;
    b.On(3);
    printf("count=%d total=%d\n", (int) b.On.Count(), b.Total);
    b.On.Clear();
    b.On(4);
    delete b;
    return 0;
}
