#include <stdio.h>
#include "set.h"
int main() {
    auto s = Set<int>();
    for (int i = 0; i < 6; i++) s.Add(i);
    s.Remove(1);
    for (int v in s) printf("%d ", v);
    printf("\n");
    return 0;
}
