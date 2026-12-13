/* EXPECT run
 * *p = v destroys the old class value once, then copies v.
 * deaths=1 last_v=1 slot=2. Returns 1 if that count changes.
 */
#include <stdio.h>

int deaths = 0;
int last_v = -1;

[[copyable_no_release]]
class Tick {
    int V;
    Tick() { V = 0; }
    Tick(int v) { V = v; }
    ~Tick() { deaths++; last_v = V; }
};

int main() {
    Tick slot = Tick(1);
    Tick neu = Tick(2);
    deaths = 0;
    last_v = -1;
    Tick *p = &slot;
    printf("before\n");
    *p = neu;
    printf("after deaths=%d last_v=%d slot=%d\n", deaths, last_v, slot.V);
    if (deaths != 1 || last_v != 1 || slot.V != 2) return 1;
    return 0;
}
