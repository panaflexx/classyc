#include <stdio.h>
void remember(int i);
int remembered();
int main() {
    for (int i = 0; i < 3; i++) remember(i);
    printf("%d\n", remembered());
    return 0;
}
