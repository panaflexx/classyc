#include <stdio.h>
#include "map.h"
int live = 0;
class Res { int V; Res(int v) { V = v; live++; } ~Res() { live--; } };
Res Bump(Res r) { return Res(r.V + 1000); }
int main() {
    {
        auto rm = Map<int, Res>();
        for (int i = 0; i < 4; i++) rm.Set(i, Res(i));
        printf("after set: %d\n", live);
        rm.Remove(0);
        printf("after remove: %d\n", live);
        for (int i = 10; i < 20; i++) rm.Set(i, Res(i));
        printf("after compaction: %d (count %d)\n", live, rm.Count());
        int v = rm.Get(1).V;
        printf("after Get: %d\n", live);
        rm.AddOrUpdate(1, Res(-1), Bump);
        printf("after AddOrUpdate: %d\n", live);
    }
    printf("end: %d\n", live);
    return 0;
}
