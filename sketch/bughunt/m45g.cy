#include <stdio.h>
#include "map.h"
int main() {
    auto m = Map<int, int>();
    long sum = 0;
    for (int i = 0; i < 1000000; i++) {
        m.Set(i, i);
        if (i >= 5000) m.Remove(i - 5000 + (i % 7));
        if (i % 50000 == 0) for (auto k, v in m) sum += v;
    }
    printf("%d %ld\n", m.Count(), sum);
    return 0;
}
