#include <stdio.h>
#include "map.h"
int main() {
    auto m = Map<String, int>();
    for (int i = 0; i < 6; i++) m[f"k{i}"] = i;
    m.Remove("k1");
    for (auto k, v in m) printf("%s=%d ", k, v);
    printf("\n");
    for (int i = 0; i < m.Count(); i++) printf("%s ", m.KeyAt(i));
    printf("\n");
    return 0;
}
