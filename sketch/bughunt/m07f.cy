#include <stdio.h>
int main() {
    String base = "b";
    String? o;
    for (int i = 0; i < 3; i++) { o = base + i; }
    printf("[%s]\n", o.Value);
    return 0;
}
