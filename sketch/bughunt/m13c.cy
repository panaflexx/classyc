#include "list.h"
#include "map.h"
#include <stdio.h>
void f() {
    int x = 1;
    x++;
    printf("x=%d\n", x);
    throw new Exception("here");
}
int main() {
    int y = 2;
    y++;
    f();
    return 0;
}
