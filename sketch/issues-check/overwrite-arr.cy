/* EXPECT run
 * arr[i] = v destroys the old element once, then copies v.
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
    Tick arr[1];
    arr[0] = Tick(1);
    deaths = 0;
    last_v = -1;
    printf("before\n");
    arr[0] = Tick(2);
    printf("after deaths=%d last_v=%d slot=%d\n", deaths, last_v, arr[0].V);
    if (deaths != 1 || last_v != 1 || arr[0].V != 2) return 1;
    return 0;
}
