#include <stdio.h>
#include "map.h"
#include "set.h"
int main() {
    auto s = Set<int>(); for (int i = 0; i < 5; i++) s.Add(i); s.Remove(1);
    for (auto x in s) printf("%d", x);
    printf(" %d|", s[0]);
    auto m = Map<int, int>(); for (int i = 0; i < 5; i++) m.Set(i, i * 10); m.Remove(0);
    for (auto k, v in m) printf("%d:%d ", k, v);
    printf("\n");
    return 0;
}
